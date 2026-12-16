"""Generate metadata-only Dashboard blocks from pinned migrations and isolated catalogs.

No database connection, credentials, provider calls or hosted writes in this module.
"""

import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = ROOT / "docs/cloud-migration-rollout-manifest.json"
CATALOG = ROOT / "docs/operations/cloud-rollout-expected-catalog.json"
RELATIONS = "(n.nspname='app_private' or (n.nspname='public' and c.relname='profiles'))"
QUERIES = {
    "identities": """select r.rolname as key,
      case when r.rolname like '%_api' then null else r.rolcanlogin end as internal_login,
      r.rolsuper as superuser,r.rolbypassrls as bypass_rls,r.rolcreatedb as create_db,
      r.rolcreaterole as create_role,r.rolinherit as inherit,
      coalesce((select jsonb_agg(jsonb_build_object('role',g.rolname,'admin',m.admin_option,
        'inherit',m.inherit_option,'set',m.set_option) order by g.rolname)
        from pg_auth_members m join pg_roles g on g.oid=m.roleid
        where m.member=r.oid),'[]') as memberships
      from pg_roles r where left(r.rolname,3)='tn_'""",
    "functions": """select
      n.nspname||'.'||p.proname||'('||oidvectortypes(p.proargtypes)||')' as key,
      pg_get_userbyid(p.proowner) as owner,p.prosecdef as security_definer,
      (select v from unnest(p.proconfig) v where v like 'search_path=%') as search_path,
      md5(pg_get_functiondef(p.oid)) as definition_md5,
      coalesce(p.proacl::text,'DEFAULT') as acl
      from pg_proc p join pg_namespace n on n.oid=p.pronamespace
      where n.nspname='app_private' and p.prokind='f'""",
    "tables": f"""select n.nspname||'.'||c.relname as key,
      pg_get_userbyid(c.relowner) as owner,c.relrowsecurity as rls,
      c.relforcerowsecurity as force_rls,coalesce(c.relacl::text,'DEFAULT') as acl
      from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where {RELATIONS} and c.relkind in ('r','p')""",
    "indexes": f"""select ni.nspname||'.'||i.relname as key,
      n.nspname||'.'||c.relname as relation,pg_get_userbyid(i.relowner) as owner,
      x.indisvalid as valid,x.indisready as ready,md5(pg_get_indexdef(i.oid)) as definition_md5
      from pg_index x join pg_class i on i.oid=x.indexrelid
      join pg_namespace ni on ni.oid=i.relnamespace join pg_class c on c.oid=x.indrelid
      join pg_namespace n on n.oid=c.relnamespace where {RELATIONS}""",
    "columns": f"""select n.nspname||'.'||c.relname||'.'||a.attname as key,
      format_type(a.atttypid,a.atttypmod) as type,not a.attnotnull as nullable,
      md5(coalesce(pg_get_expr(d.adbin,d.adrelid),'')) as default_md5
      from pg_attribute a join pg_class c on c.oid=a.attrelid
      join pg_namespace n on n.oid=c.relnamespace
      left join pg_attrdef d on d.adrelid=c.oid and d.adnum=a.attnum
      where {RELATIONS} and c.relkind in ('r','p') and a.attnum>0 and not a.attisdropped""",
    "constraints": f"""select n.nspname||'.'||c.relname||'.'||x.conname as key,
      md5(pg_get_constraintdef(x.oid)) as definition_md5,x.convalidated as validated
      from pg_constraint x join pg_class c on c.oid=x.conrelid
      join pg_namespace n on n.oid=c.relnamespace where {RELATIONS}""",
    "policies": f"""select n.nspname||'.'||c.relname||'.'||p.polname as key,
      p.polcmd as command,p.polpermissive as permissive,
      (select string_agg(case when r=0 then 'PUBLIC' else pg_get_userbyid(r) end,','
         order by case when r=0 then 'PUBLIC' else pg_get_userbyid(r) end)
         from unnest(p.polroles) r) as roles,
      md5(coalesce(pg_get_expr(p.polqual,p.polrelid),'')) as using_md5,
      md5(coalesce(pg_get_expr(p.polwithcheck,p.polrelid),'')) as check_md5
      from pg_policy p join pg_class c on c.oid=p.polrelid
      join pg_namespace n on n.oid=c.relnamespace where {RELATIONS}""",
    "column_grants": f"""select n.nspname||'.'||c.relname||'.'||a.attname||':'||
      case when x.grantee=0 then 'PUBLIC' else pg_get_userbyid(x.grantee) end||':'||
      x.privilege_type||':'||pg_get_userbyid(x.grantor) as key,x.is_grantable as grantable
      from pg_attribute a join pg_class c on c.oid=a.attrelid
      join pg_namespace n on n.oid=c.relnamespace
      cross join lateral aclexplode(a.attacl) x
      where {RELATIONS} and a.attnum>0 and not a.attisdropped""",
    "triggers": f"""select n.nspname||'.'||c.relname||'.'||t.tgname as key,
      t.tgenabled as enabled,md5(pg_get_triggerdef(t.oid)) as definition_md5
      from pg_trigger t join pg_class c on c.oid=t.tgrelid
      join pg_namespace n on n.oid=c.relnamespace where {RELATIONS} and not t.tgisinternal""",
}


def source_scope():
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    names, indexes, renames = set(), set(), []
    for entry in manifest["migrations"]:
        raw = subprocess.check_output(
            ["git", "show", "HEAD:" + entry["file"]],
            cwd=ROOT,
        )
        if len(raw) != entry["bytes"] or hashlib.sha256(raw).hexdigest() != entry["sha256_git_lf"]:
            raise ValueError("Pinned migration integrity mismatch")
        text = raw.decode()
        names.update(
            re.findall(
                r"create\s+(?:or\s+replace\s+)?function\s+app_private\.([a-z_][a-z_0-9]*)\s*\(",
                text,
                re.IGNORECASE,
            )
        )
        indexes.update(
            re.findall(
                r"create\s+(?:unique\s+)?index\s+([a-z_][a-z_0-9]*)",
                text,
                re.IGNORECASE,
            )
        )
        for before, arguments, after in re.findall(
            r"alter\s+function\s+app_private\.([a-z_][a-z_0-9]*)\s*\(([^;()]*)\)\s+rename\s+to\s+([a-z_][a-z_0-9]*)",
            text,
            re.IGNORECASE | re.DOTALL,
        ):
            names.update((before, after))
            renames.append(
                {
                    "migration": entry["version"],
                    "from": before,
                    "arguments": " ".join(arguments.split()),
                    "to": after,
                }
            )
    return {
        "function_names": sorted(names),
        "explicit_index_names": sorted(indexes),
        "renames": renames,
    }


def quote(value):
    return "'" + value.replace("'", "''") + "'"


def block(identifier, title, sql, expected):
    return (
        f"-- BLOCK {identifier}: {title}\n-- EXPECT: {expected}\n"
        "-- STOP: any SQL error/timeout, wrong target, or mismatch; ROLLBACK then report.\n"
        "begin isolation level repeatable read read only;\n"
        "set local statement_timeout='10s';\n" + sql.strip().rstrip(";") + ";\nrollback;\n"
    )


def comparison(section, expected):
    payload = quote(json.dumps(expected, separators=(",", ":"), ensure_ascii=False))
    return f"""with expected as (select value as row from jsonb_array_elements({payload}::jsonb)),
      actual as (select to_jsonb(q) as row from ({QUERIES[section]}) q),
      differences as (select coalesce(e.row->>'key',a.row->>'key') as key,
        e.row as expected,a.row as actual from expected e full join actual a
        on e.row->>'key'=a.row->>'key' where e.row is distinct from a.row)
      select '{section}' as section,(select count(*) from expected) as expected_count,
        (select count(*) from actual) as actual_count,count(*) as mismatch_count,
        coalesce(jsonb_agg(to_jsonb(d) order by key) filter(where key is not null),'[]')
        as mismatches from differences d"""


def generate(catalog):
    scope = source_scope()
    if catalog["source_scope"] != scope:
        raise ValueError("Catalog does not match automatic function/rename/index scope")
    final_names = {
        r["key"].split(".", 1)[1].split("(", 1)[0] for r in catalog["final"]["functions"]
    }
    if not set(scope["function_names"]) <= final_names:
        raise ValueError("Final catalog omits a created or renamed function")
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    values = ",".join("(" + quote(m["version"]) + ")" for m in manifest["migrations"])
    version_paths = (
        subprocess.check_output(
            ["git", "ls-tree", "-r", "--name-only", "HEAD", "supabase/migrations"], cwd=ROOT
        )
        .decode()
        .splitlines()
    )
    versions = [Path(p).name.split("_", 1)[0] for p in version_paths if p.endswith(".sql")]
    if len(versions) != 24:
        raise ValueError("Approved 24-version scope changed")
    all_values = ",".join("(" + quote(v) + ")" for v in versions)

    def history_sql(preflight):
        where = "where version not in (select version from pending)" if preflight else ""
        return f"""with pending(version) as (values {values}),
          all_versions(version) as (values {all_values}),
          expected as (select version from all_versions {where}),
          actual as (select version::text from supabase_migrations.schema_migrations)
          select (select count(*) from actual) as recorded,
          (select count(*) from actual where version in
            (select version from pending)) as pending_recorded,
          (select count(*) from expected e where not exists
            (select 1 from actual a where a.version=e.version)) as missing,
          (select count(*) from actual a where not exists
            (select 1 from expected e where e.version=a.version)) as unexpected"""

    pending = set(scope["explicit_index_names"])
    baseline_indexes = {x["key"] for x in catalog["baseline"]["indexes"]}
    pending.update(
        x["key"].split(".", 1)[1]
        for x in catalog["final"]["indexes"]
        if x["key"] not in baseline_indexes
    )
    names = ",".join(quote(n) for n in sorted(pending))
    role_values = ",".join(
        "(" + quote(r) + ")" for m in manifest["migrations"] for r in m["creates_roles"]
    )
    table_values = ",".join(
        "(" + quote(r) + ")" for m in manifest["migrations"] for r in m["creates_tables_literal"]
    )
    pre = [
        block(
            "P01",
            "Target and baseline prerequisites",
            """select current_database() as database,
      current_user as inspector,current_setting('transaction_read_only') as read_only,
      current_setting('server_version') as server_version,
      to_regclass('supabase_migrations.schema_migrations') is not null as migration_registry,
      to_regclass('app_private.source_ingestion_reservations') is not null as ingestion_table,
      to_regclass('app_private.ai_runs') is not null as ai_runs,
      (select extversion from pg_extension where extname='vector') as vector_version,
      (select extversion from pg_extension where extname='pgcrypto') as pgcrypto_version""",
            "Operator verifies project yfckoueypahwxajjhqmb; database postgres; read_only "
            "on; PG17; required objects present; vector0.8.2/pgcrypto1.3 or STOP for "
            "review",
        )
    ]
    pre.append(
        block(
            "P02",
            "Migration history",
            history_sql(True),
            "18 recorded, pending_recorded=0, missing=0, unexpected=0 "
            "against exact approved baseline versions",
        )
    )
    pre.append(
        block(
            "P03",
            "Pending role/table/index collisions",
            f"""with roles(name) as (values {role_values}),
      tables(name) as (values {table_values})
      select 'role' as kind,name from roles where exists(select 1 from pg_roles where rolname=name)
      union all select 'table',name from tables where to_regclass(name) is not null
      union all select 'index_or_relation',c.relname
      from pg_class c join pg_namespace n on n.oid=c.relnamespace
      where n.nspname='app_private' and c.relname in ({names}) order by kind,name""",
            "0 rows; includes implicit constraint indexes from isolated final catalog and "
            "explicit CREATE INDEX names",
        )
    )
    for i, section in enumerate(QUERIES, 4):
        pre.append(
            block(
                f"P{i:02}",
                section + " vs exact baseline",
                comparison(section, catalog["baseline"][section]),
                "mismatch_count=0; metadata only, not object bodies or data",
            )
        )
    activity = """select 'ingestion_running' as metric,count(*) as count
      from app_private.source_ingestion_reservations where status='RUNNING'
      union all select 'ingestion_expired_running',count(*)
        from app_private.source_ingestion_reservations
        where status='RUNNING' and lease_until<=clock_timestamp()
      union all select 'ingestion_historical_reservations',count(*)
        from app_private.source_ingestion_reservations
        where status<>'RUNNING'
      union all select 'ai_active_jobs',count(*) from app_private.ai_runs
        where status in ('QUEUED','RUNNING')
      union all select 'ai_expired_active_jobs',count(*) from app_private.ai_runs
        where status in ('QUEUED','RUNNING')
        and deadline_at<=clock_timestamp()
      union all select 'source_private_media_marker',count(*) from app_private.source_versions
        where processing_meta ? 'private_media_id'
      union all select 'duplicate_operator_replay_groups',count(*) from
        (select processor,details->>'operation_id' from app_private.audit_events
         where action='ai_operator_command' and details->>'operation_id' is not null
         group by processor,details->>'operation_id' having count(*)>1) d"""
    pre.append(
        block(
            "P13",
            "Aggregates only; no identifiers or payloads",
            activity,
            "running/expired/active/marker/duplicates counts 0 for GO; historical "
            "reservations may be nonzero and must be preserved, not refunded",
        )
    )
    post = [
        block(
            "V01",
            "Exact history and pending tables",
            history_sql(False),
            "24 recorded, pending_recorded=6, missing=0, unexpected=0; "
            "repeat P01 target verification",
        )
    ]
    for i, section in enumerate(QUERIES, 2):
        post.append(
            block(
                f"V{i:02}",
                section + " vs approved final schema",
                comparison(section, catalog["final"][section]),
                "mismatch_count=0; any owner/ACL/search_path/definition difference "
                "requires STOP and review",
            )
        )
    post.append(
        block(
            "V11",
            "Aggregates after rollout",
            activity,
            "same historical/business counts as preflight under drained writes; no new "
            "running jobs or source marker; no fake operational configuration",
        )
    )
    post.append(
        block(
            "V12",
            "No operational setup created by migration",
            """select
      (select count(*) from app_private.ai_admin_jobs) as provider_jobs,
      (select count(*) from app_private.ai_runtime_calls) as provider_calls,
      (select count(*) from app_private.ai_provider_versions) as providers,
      (select count(*) from app_private.ai_provider_credentials) as credentials,
      (select count(*) from app_private.ai_provider_verifications) as verifications,
      (select count(*) from app_private.rag_indexes) as derived_indexes,
      (select count(*) from app_private.embedding_space_equivalences) as equivalences""",
            "all 0 for initial six-migration rollout; no automatic bootstrap/activation",
        )
    )
    return {
        "docs/operations/cloud-rollout-preflight.sql": "\n".join(pre),
        "docs/operations/cloud-rollout-postflight.sql": "\n".join(post),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    catalog = json.loads(CATALOG.read_text(encoding="utf-8"))
    for filename, text in generate(catalog).items():
        path = ROOT / filename
        if args.check:
            if path.read_text(encoding="utf-8") != text:
                raise SystemExit("Generated SQL drift: " + filename)
        else:
            path.write_bytes(text.encode())
    print("Catalog/function/rename/index scope and independent SQL blocks PASS")


if __name__ == "__main__":
    main()
