"""Validate a private question bundle; --database-check rolls back, --apply commits locally."""

import argparse
import json
import os
import sys
from contextlib import contextmanager
from pathlib import Path
from urllib.parse import parse_qsl, urlsplit
from uuid import UUID

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))

from psycopg import Error, connect  # noqa: E402
from psycopg.rows import dict_row  # noqa: E402

from app.content.authoring_repository import ContentError  # noqa: E402
from app.core.database import DatabaseUnavailable, _check_module_connection  # noqa: E402
from app.questions.importer import QuestionImportRepository, load_bundle  # noqa: E402


class LocalImportDatabase:
    def __init__(self, url):
        target = urlsplit(url)
        if target.scheme not in ("postgres", "postgresql") or target.hostname not in (
            "localhost",
            "127.0.0.1",
            "::1",
        ):
            raise ValueError(
                "This phase accepts a local database only; hosted imports are disabled"
            )
        if any(
            key.lower() in {"host", "hostaddr", "service", "servicefile"}
            for key, _ in parse_qsl(target.query)
        ):
            raise ValueError("Connection routing overrides are disabled for local imports")
        self.hostaddr = "::1" if target.hostname == "::1" else "127.0.0.1"
        self.url = url

    @contextmanager
    def transaction(self, user):
        try:
            with connect(
                self.url,
                hostaddr=self.hostaddr,
                autocommit=True,
                row_factory=dict_row,
                connect_timeout=5,
                prepare_threshold=None,
            ) as c:
                _check_module_connection(c, "tn_content_api", "tn_content")
                with c.transaction():
                    c.execute("set local role tn_content")
                    c.execute("select set_config('request.jwt.claim.sub',%s,true)", (str(user),))
                    c.execute("set local statement_timeout='30s'")
                    yield c
        except Error as error:
            raise DatabaseUnavailable from error


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--report", type=Path)
    parser.add_argument("--actor", type=UUID)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--database-check", action="store_true")
    mode.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    try:
        manifest, items, issues = load_bundle(args.manifest)
        report = {
            "valid": not issues,
            "applied": False,
            "database_checked": False,
            "version": manifest["version"],  # Compatibility alias for package_version.
            "schema_version": manifest["schema_version"],
            "package_version": manifest["package_version"],
            "source_format": manifest["source_format"],
            "sha256": manifest["sha256"],
            "item_count": len(items),
            "family_count": len({q.question_family_id for q in items}),
            "content_version_present": sum("content_version" in q.model_fields_set for q in items),
            "content_version_missing": sum(
                "content_version" not in q.model_fields_set for q in items
            ),
            "revision_history_present": sum(
                "revision_history" in q.model_fields_set for q in items
            ),
            "issues": issues,
        }
        if not issues and (args.database_check or args.apply):
            if not args.actor:
                parser.error("--actor is required for database operations")
            url = os.environ.get("ITERPREP_IMPORT_DATABASE_URL", "")
            if not url:
                parser.error("Set ITERPREP_IMPORT_DATABASE_URL explicitly for a local DB")
            report.update(
                QuestionImportRepository(LocalImportDatabase(url)).import_bank(
                    args.actor, manifest, items, apply=args.apply
                )
            )
        output = json.dumps(report, ensure_ascii=False, indent=2)
        if args.report:
            args.report.parent.mkdir(parents=True, exist_ok=True)
            args.report.write_text(output + "\n", encoding="utf-8")
        print(output)
        return 0 if not issues else 1
    except ContentError as error:
        print(json.dumps({"valid": False, "code": error.code, "applied": False}))
    except Exception as error:
        # Never echo validation payloads, answer keys or database credentials.
        print(json.dumps({"valid": False, "error_type": type(error).__name__, "applied": False}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
