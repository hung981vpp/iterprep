"""Import onboarding taxonomy/drafts using the existing restricted Content login.

Default: run the whole import then roll back. --apply commits. Never publishes,
sets measurement targets, grants roles, or changes an existing framework.
"""

import argparse
import json
import re
import sys
from collections import Counter
from pathlib import Path
from uuid import NAMESPACE_URL, UUID, uuid5

from psycopg.types.json import Jsonb

ROOT = Path(__file__).resolve().parents[1]
# Reuse the backend package when invoked from the repository scripts directory.
sys.path.insert(0, str(ROOT / "backend"))

from app.content.authoring_repository import ContentError, ContentRepository  # noqa: E402
from app.core.database import ModuleDatabase  # noqa: E402
from app.core.settings import Settings  # noqa: E402


class RollbackPreview(Exception):
    pass


def load_catalog(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    if data["publication_status"] != "DRAFT" or data["targets_status"] != "AWAITING_EXPERT_INPUT":
        raise ValueError("Only drafts without measurement targets may be imported")
    pattern = re.compile(r"[a-z][a-z0-9_]{0,63}\Z")
    indexes = {}
    for key in ("technologies", "skills"):
        values = data[key]
        codes = [item["code"] for item in values]
        if len(codes) != len(set(codes)) or any(not pattern.fullmatch(c) for c in codes):
            raise ValueError("Duplicate or invalid catalog code")
        if any(not item["name"].strip() or len(item["name"]) > 160 for item in values):
            raise ValueError("Invalid catalog name")
        indexes[key] = set(codes)
    families = set()
    covered = set()
    for track in data["tracks"]:
        if track["role"] not in data["roles"] or track["technology"] not in indexes["technologies"]:
            raise ValueError("Unknown role/technology reference")
        if set(track["levels"]) != {"INTERN", "FRESHER"}:
            raise ValueError("Both onboarding levels must have a proposal")
        for level, codes in track["levels"].items():
            family = (track["role"], level, track["technology"])
            if family in families or not codes or len(codes) != len(set(codes)):
                raise ValueError("Duplicate framework or invalid skill proposal")
            if set(codes) - indexes["skills"]:
                raise ValueError("Unknown skill reference")
            families.add(family)
            covered.add(track["role"])
    if covered != set(data["roles"]):
        raise ValueError("Every role must be covered")
    return data


def import_catalog(repository, actor, data, *, apply=False):
    counts = Counter(
        technologies_created=0, skills_created=0, drafts_created=0, families_preserved=0
    )
    try:
        with repository.transaction(actor) as connection:
            connection.execute(
                "select pg_advisory_xact_lock(hashtextextended('iterprep.catalog.import',0))"
            )
            roles = {
                row["code"]: row["id"]
                for row in connection.execute(
                    "select id,code from app_private.career_roles "
                    "where is_active order by code for share"
                ).fetchall()
            }
            if set(roles) != set(data["roles"]):
                raise ValueError(
                    "Active roles differ from the manifest; update the catalog before importing"
                )

            def audit(entity, identifier, details):
                connection.execute(
                    """insert into app_private.audit_events
                    (actor_user_id,processor,action,entity_type,entity_id,details,outcome)
                    values (%s,'scripts/seed_onboarding_catalog.py',%s,%s,%s,%s,'SUCCESS')""",
                    (
                        actor,
                        "content.catalog.import",
                        entity,
                        identifier,
                        Jsonb({"catalog_version": data["catalog_version"], **details}),
                    ),
                )

            for technology in data["technologies"]:
                code, name = technology["code"], technology["name"]
                inserted = connection.execute(
                    """insert into app_private.technologies(code,name) values(%s,%s)
                    on conflict(code) do nothing returning code""",
                    (code, name),
                ).fetchone()
                existing = connection.execute(
                    "select name,is_active from app_private.technologies where code=%s for share",
                    (code,),
                ).fetchone()
                if existing["name"] != name or not existing["is_active"]:
                    raise ValueError("An existing technology conflicts with the manifest")
                if inserted:
                    counts["technologies_created"] += 1
                    audit(
                        "technologies",
                        uuid5(NAMESPACE_URL, f"tn247:technologies:{code}"),
                        {"code": code},
                    )

            for skill in data["skills"]:
                code = skill["code"]
                inserted = connection.execute(
                    """insert into app_private.skills(code,name,description) values(%s,%s,%s)
                    on conflict(code) do nothing returning id""",
                    (code, skill["name"], skill["description"]),
                ).fetchone()
                existing = connection.execute(
                    "select name,is_active from app_private.skills where code=%s for share", (code,)
                ).fetchone()
                if existing["name"] != skill["name"] or not existing["is_active"]:
                    raise ValueError("An existing skill conflicts with the manifest")
                if inserted:
                    counts["skills_created"] += 1
                    audit("skills", inserted["id"], {"code": code})

            for track in data["tracks"]:
                for level, proposed_skills in track["levels"].items():
                    family = {
                        "career_role_id": roles[track["role"]],
                        "level": level,
                        "technology": track["technology"],
                    }
                    repository._family_lock(connection, family)
                    existing = connection.execute(
                        """select id from app_private.frameworks
                        where career_role_id=%s and level=%s and technology=%s for update""",
                        (family["career_role_id"], level, family["technology"]),
                    ).fetchone()
                    if existing:
                        counts["families_preserved"] += 1
                        continue
                    identifier = connection.execute(
                        """insert into app_private.frameworks
                        (career_role_id,level,technology,version,created_by)
                        values(%s,%s,%s,1,%s) returning id""",
                        (family["career_role_id"], level, family["technology"], actor),
                    ).fetchone()["id"]
                    counts["drafts_created"] += 1
                    audit(
                        "frameworks",
                        identifier,
                        {
                            "role": track["role"],
                            "level": level,
                            "technology": family["technology"],
                            "proposed_skill_codes": proposed_skills,
                            "targets_status": data["targets_status"],
                            "status": "DRAFT",
                        },
                    )
            if not apply:
                raise RollbackPreview
    except RollbackPreview:
        pass
    return {"applied": apply, "catalog_version": data["catalog_version"], **counts}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--actor",
        type=UUID,
        required=True,
        help="Existing active admin/expert authorizing this import",
    )
    parser.add_argument(
        "--apply", action="store_true", help="Commit the import; default is rollback preview"
    )
    args = parser.parse_args()
    database = None
    try:
        data = load_catalog(ROOT / "supabase/catalog/onboarding-v1.json")
        settings = Settings(_env_file=ROOT / "backend/.env")
        database = ModuleDatabase(
            settings.content_database_url.get_secret_value(), role="tn_content", max_size=1
        )
        database.open()
        result = import_catalog(ContentRepository(database), args.actor, data, apply=args.apply)
        print(json.dumps(result, ensure_ascii=False))
    except ContentError as error:
        print(json.dumps({"error": error.code}), file=sys.stderr)
        return 1
    except ValueError:
        # Settings validation errors can contain credentials. Never echo their values.
        print("Import validation failed; no changes committed.", file=sys.stderr)
        return 1
    except Exception as error:
        print(f"Import failed ({type(error).__name__}); no changes committed.", file=sys.stderr)
        return 1
    finally:
        if database is not None:
            database.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
