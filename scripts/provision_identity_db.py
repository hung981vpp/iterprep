"""Provision a migrated API module login; keep credentials only in backend/.env.

Run using backend/.venv/Scripts/python.exe from any working directory.
Does not rotate an existing login's password or print connection credentials.
"""

import json
from pathlib import Path
import secrets
import subprocess
import tempfile
from urllib.parse import quote, urlsplit

from dotenv import dotenv_values, set_key

ROOT = Path(__file__).resolve().parents[1]
PROJECT = "yfckoueypahwxajjhqmb"


def run_sql(sql: str):
    scratch = ROOT / "tmp"
    scratch.mkdir(exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", suffix=".sql", encoding="utf-8", dir=scratch, delete=False) as file:
        file.write(sql)
        path = Path(file.name)
    try:
        result = subprocess.run(
            ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
             str(ROOT / "scripts/supabase.ps1"), "db", "query", "--linked", "--file", str(path),
             "--output-format", "json"],
            cwd=ROOT, capture_output=True, text=True, encoding="utf-8",
        )
        if result.returncode:
            # CLI diagnostics can quote SQL; never print them for credential-bearing statements.
            raise RuntimeError("Provisioning failed. No credentials were printed; check role state via CLI.")
        output = result.stdout
        return json.loads(output[output.index("{"):]).get("rows", [])
    finally:
        path.unlink(missing_ok=True)


def main(module="identity"):
    if module not in ("identity", "learning", "content"):
        raise ValueError("Unsupported module")
    login = f"tn_{module}_api"
    env_key = "DATABASE_URL" if module == "identity" else f"{module.upper()}_DATABASE_URL"
    if (ROOT / "supabase/.temp/project-ref").read_text().strip() != PROJECT:
        raise RuntimeError("Link the intended project before provisioning.")
    env_file = ROOT / "backend/.env"
    existing = dotenv_values(env_file) if env_file.exists() else {}
    if existing.get(env_key):
        print(f"{env_key} already configured; credentials were not changed.")
        return
    state = run_sql(f"select rolcanlogin from pg_roles where rolname='{login}';")
    if len(state) != 1 or state[0]["rolcanlogin"]:
        raise RuntimeError(f"Expected a migrated NOLOGIN {login} role. Refusing password rotation.")
    password = secrets.token_urlsafe(48)
    pooler = urlsplit((ROOT / "supabase/.temp/pooler-url").read_text().strip())
    if not pooler.hostname or pooler.port != 5432 or pooler.path != "/postgres":
        raise RuntimeError("Unexpected session pooler metadata.")
    # Password is a newly generated URL-safe value, never shell-interpolated or passed on argv.
    run_sql(f"""begin;
        alter role {login} with login password '{password}' connection limit 8;
        alter role {login} set search_path = pg_catalog;
        alter role {login} set statement_timeout = '5s';
        alter role {login} set idle_in_transaction_session_timeout = '10s';
        select 'identity_login_provisioned' as result;
        commit;""")
    if not env_file.exists():
        env_file.write_text((ROOT / "backend/.env.example").read_text(encoding="utf-8"), encoding="utf-8")
    url = (f"postgresql://{login}.{PROJECT}:{quote(password, safe='')}@"
           f"{pooler.hostname}:{pooler.port}/postgres?sslmode=verify-full")
    set_key(env_file, env_key, url)
    print(f"{module} login provisioned. {env_key} saved to ignored backend/.env; no credentials displayed.")


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--module", choices=("identity", "learning", "content"), default="identity")
    main(parser.parse_args().module)
