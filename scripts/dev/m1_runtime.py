"""Isolated M1 development environment; never connects to an existing Cloud DB.

Run with the backend Python environment. Auth is the existing real Supabase
verifier. Only the generated loopback PostgreSQL receives fixtures/user mirrors.
"""

import argparse
import datetime as dt
import hashlib
import ipaddress
import json
import secrets
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import parse_qs, quote, urlencode, urlsplit
from uuid import NAMESPACE_URL, UUID, uuid5

from psycopg.types.json import Jsonb

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "backend"))
OUT = ROOT / "tmp/m1-development"
NAME = "iterprep-m1-pg"
PORT = 55441
IMAGE = "iterprep-gate-i-pg17:synthetic-20261217"


def config():
    value = json.loads((OUT / "private/runtime.json").read_text())
    if value["host"] != "127.0.0.1" or value["port"] != PORT or value["dbname"] != "iterprep_m1":
        raise ValueError("Refuse non-M1 database target")
    settings = value["settings"]
    expected = {
        "database_url": "tn_identity_api",
        "learning_database_url": "tn_learning_api",
        "content_database_url": "tn_content_api",
    }
    if set(settings) - (set(expected) | {"supabase_url", "app_name"}):
        raise ValueError("Refuse settings outside M1 scope")
    for key, login in expected.items():
        parsed = urlsplit(settings[key])
        query = parse_qs(parsed.query)
        if (
            parsed.scheme != "postgresql"
            or parsed.hostname != "127.0.0.1"
            or parsed.port != PORT
            or parsed.path != "/iterprep_m1"
            or parsed.username != login
            or query.get("sslmode") != ["verify-full"]
            or query.get("sslrootcert") != [str(OUT / "certs/ca.pem")]
        ):
            raise ValueError("Refuse non-M1 module database target")
    return value


def connect():
    import psycopg

    c = config()
    return psycopg.connect(
        host=c["host"],
        port=c["port"],
        dbname=c["dbname"],
        user="postgres",
        password=c["postgres_password"],
        sslmode="verify-full",
        sslrootcert=str(OUT / "certs/ca.pem"),
        autocommit=True,
    )


def docker(*args):
    p = subprocess.run(["docker", *args], capture_output=True, text=True)
    if p.returncode:
        raise RuntimeError("Local Docker operation failed: " + args[0])
    return p.stdout.strip()


def initialize():
    if (OUT / "private/runtime.json").exists():
        raise ValueError("M1 already initialized; retained data is not reset")
    import psycopg
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import rsa
    from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID
    from psycopg import sql

    for folder in [OUT / "certs", OUT / "private"]:
        folder.mkdir(parents=True, exist_ok=True)
    now = dt.datetime.now(dt.UTC)
    cakey = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    subject = x509.Name(
        [x509.NameAttribute(NameOID.COMMON_NAME, "IterPrep M1 local development CA")]
    )
    ca = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(subject)
        .public_key(cakey.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - dt.timedelta(minutes=5))
        .not_valid_after(now + dt.timedelta(days=7))
        .add_extension(x509.BasicConstraints(ca=True, path_length=0), True)
        .sign(cakey, hashes.SHA256())
    )
    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    cert = (
        x509.CertificateBuilder()
        .subject_name(x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, "localhost")]))
        .issuer_name(subject)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - dt.timedelta(minutes=5))
        .not_valid_after(now + dt.timedelta(days=7))
        .add_extension(x509.BasicConstraints(ca=False, path_length=None), True)
        .add_extension(
            x509.SubjectAlternativeName(
                [
                    x509.DNSName("localhost"),
                    x509.IPAddress(ipaddress.ip_address("127.0.0.1")),
                ]
            ),
            False,
        )
        .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), False)
        .sign(cakey, hashes.SHA256())
    )
    (OUT / "certs/ca.pem").write_bytes(ca.public_bytes(serialization.Encoding.PEM))
    (OUT / "certs/server.crt").write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    (OUT / "private/server.key").write_bytes(
        key.private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.PKCS8,
            serialization.NoEncryption(),
        )
    )
    passwords = {
        n: secrets.token_urlsafe(32)
        for n in ["postgres", "tn_identity_api", "tn_learning_api", "tn_content_api"]
    }
    (OUT / "private/postgres.pass").write_text(passwords["postgres"])
    c = dict(
        host="127.0.0.1",
        port=PORT,
        dbname="iterprep_m1",
        postgres_password=passwords["postgres"],
    )
    public = json.loads((ROOT / "mobile/config/development.json").read_text())
    c["settings"] = {
        "supabase_url": public["SUPABASE_URL"],
        "app_name": "IterPrep M1 isolated development",
    }
    for module in ["identity", "learning", "content"]:
        login = "tn_" + module + "_api"
        c["settings"]["database_url" if module == "identity" else module + "_database_url"] = (
            "postgresql://"
            + login
            + ":"
            + quote(passwords[login], safe="")
            + "@127.0.0.1:"
            + str(PORT)
            + "/iterprep_m1?"
            + urlencode(dict(sslmode="verify-full", sslrootcert=str(OUT / "certs/ca.pem")))
        )
    (OUT / "private/runtime.json").write_text(json.dumps(c), encoding="utf8")
    start = """set -eu
mkdir -p /data/db; chown -R 65534:65534 /data
if test ! -f /data/db/PG_VERSION; then
  su -s /bin/sh nobody -c '/usr/libexec/postgresql17/initdb -D /data/db -U postgres \
  --pwfile=/private/postgres.pass --auth-host=scram-sha-256 --auth-local=trust' >/data/init.log;
  printf '\nhostssl all all 0.0.0.0/0 scram-sha-256\n' >> /data/db/pg_hba.conf
fi
cp /private/server.key /data/db/server.key; cp /certs/server.crt /data/db/server.crt
chown 65534:65534 /data/db/server.key /data/db/server.crt; chmod 600 /data/db/server.key
exec su -s /bin/sh nobody -c '/usr/libexec/postgresql17/postgres -D /data/db -c listen_addresses=* \
-c ssl=on -c unix_socket_directories=/data'
"""
    (OUT / "certs/start.sh").write_bytes(start.encode())
    docker("volume", "create", "--label", "iterprep.scope=m1", "iterprep-m1-data")
    args = [
        "run",
        "-d",
        "--pull=never",
        "--name",
        NAME,
        "--label",
        "iterprep.scope=m1",
        "-p",
        f"127.0.0.1:{PORT}:5432",
        "--read-only",
        "--mount",
        "type=volume,src=iterprep-m1-data,dst=/data",
        "--tmpfs",
        "/tmp:rw,size=64m",
    ]
    for source, target in [
        (OUT / "certs", "/certs"),
        (OUT / "private", "/private"),
        (
            Path("E:/DATN/InterPrep/tmp/pr34-pg17-rootfs/usr/share/icu"),
            "/usr/share/icu",
        ),
        (
            Path("E:/DATN/InterPrep/tmp/pr34-pg17-rootfs/usr/share/zoneinfo"),
            "/usr/share/zoneinfo",
        ),
    ]:
        args += ["--mount", f"type=bind,src={source},dst={target},readonly"]
    docker(*args, IMAGE, "/bin/sh", "/certs/start.sh")
    for _ in range(30):
        try:
            with psycopg.connect(
                host="127.0.0.1",
                port=PORT,
                user="postgres",
                password=passwords["postgres"],
                dbname="postgres",
                sslmode="verify-full",
                sslrootcert=str(OUT / "certs/ca.pem"),
                autocommit=True,
                connect_timeout=1,
            ) as master:
                master.execute("create database iterprep_m1")
            break
        except psycopg.OperationalError:
            time.sleep(1)
    else:
        raise RuntimeError("Local PostgreSQL startup failed")
    with connect() as db:
        db.execute(
            "create role anon; create role authenticated; create role service_role "
            "bypassrls; create schema auth; create table auth.users(id uuid primary "
            "key,raw_user_meta_data jsonb default '{}'); create function auth.uid() "
            "returns uuid language sql stable as $$select "
            "nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$; grant "
            "usage on schema auth to anon,authenticated;",
            prepare=False,
        )
        for p in sorted((ROOT / "supabase/migrations").glob("*.sql")):
            db.execute(p.read_text(encoding="utf-8-sig"), prepare=False)
        for module in ["identity", "learning", "content"]:
            login = "tn_" + module + "_api"
            db.execute(
                sql.SQL("alter role {} login password {} connection limit 8").format(
                    sql.Identifier(login), sql.Literal(passwords[login])
                )
            )
        expert = uuid5(NAMESPACE_URL, "iterprep/m1/local-catalog-author")
        db.execute(
            "insert into auth.users(id,raw_user_meta_data) values(%s,%s)",
            (expert, Jsonb({"name": "DEV ONLY catalog author"})),
        )
        db.execute(
            "insert into app_private.user_roles(user_id,role_code) values(%s,'expert')",
            (expert,),
        )
        db.execute(
            "insert into app_private.technologies(code,name) values('python','Python (DEV ONLY)')"
        )
        skill = db.execute(
            "insert into app_private.skills(code,name) values('dev_m1_sql','SQL (DEV "
            "ONLY)') returning id"
        ).fetchone()[0]
        for level in ["INTERN", "FRESHER"]:
            f = db.execute(
                "insert into "
                "app_private.frameworks(career_role_id,level,technology,version,created_b"
                "y) select id,%s,'python',1,%s from app_private.career_roles where "
                "code='backend_developer' returning id",
                (level, expert),
            ).fetchone()[0]
            db.execute(
                "insert into app_private.framework_skills values(%s,%s,1,0,true)",
                (f, skill),
            )
            db.execute(
                "update app_private.frameworks set "
                "status='PUBLISHED',published_at=now(),approved_by=%s,approval_note='LOCA"
                "L DEVELOPMENT FIXTURE ONLY; not an assessment framework' where id=%s",
                (expert, f),
            )
    print(
        "M1 local PostgreSQL initialized with original migrations, restricted "
        "logins and DEV ONLY catalog; Cloud DB untouched",
        flush=True,
    )


def seed_user():
    record = json.loads((OUT / "private/verified-subject.json").read_text())
    user = UUID(record["subject"])
    with connect() as db:
        db.execute(
            "insert into auth.users(id,raw_user_meta_data) values(%s,%s) on "
            "conflict(id) do nothing",
            (user, Jsonb({"name": "M1 test learner"})),
        )
    print(
        "Verified real Auth subject mirrored to local development DB only; "
        "learner role from original trigger"
    )


def development_settings():
    from app.core.settings import Settings

    class InitOnlySettings(Settings):
        @classmethod
        def settings_customise_sources(
            cls, settings_cls, init_settings, env_settings, dotenv_settings, file_secret_settings
        ):
            # Even unrelated Cloud DSNs/provider keys in the parent shell or .env
            # must not enable another module in this isolated development process.
            return (init_settings,)

    return InitOnlySettings(_env_file=None, **config()["settings"])


def serve():
    import uvicorn

    from app.factory import create_app

    app = create_app(development_settings())

    @app.middleware("http")
    async def evidence(request, call_next):
        actor = None
        token = request.headers.get("authorization", "")
        if token.startswith("Bearer "):
            try:
                principal = app.state.token_verifier.verify(token[7:])
                subject = str(principal.user_id)
                actor = hashlib.sha256(subject.encode()).hexdigest()
                path = OUT / "private/verified-subject.json"
                if not path.exists():
                    path.write_text(json.dumps(dict(subject=subject)), encoding="utf8")
            except Exception:
                pass
        response = await call_next(request)
        with (OUT / "requests.jsonl").open("a", encoding="utf8") as file:
            file.write(
                json.dumps(
                    dict(
                        at=dt.datetime.now(dt.UTC).isoformat(),
                        method=request.method,
                        path=request.url.path,
                        status=response.status_code,
                        actor_sha256=actor,
                    )
                )
                + "\n"
            )
        return response

    uvicorn.run(app, host="127.0.0.1", port=8017, access_log=False)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["init", "serve", "seed-user"])
    args = parser.parse_args()
    {"init": initialize, "serve": serve, "seed-user": seed_user}[args.action]()
