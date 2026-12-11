"""Digest handoff: exact push output, immutable artifact and verified upstream CI."""

import argparse
import hashlib
import io
import json
import os
import re
import sys
import urllib.error
import urllib.parse
import urllib.request
import zipfile
from pathlib import Path

REPO = "hung981vpp/iterprep"
IMAGE = "ghcr.io/hung981vpp/iterprep-api-private"
SHA = re.compile(r"[0-9a-f]{40}\Z")
DIGEST = re.compile(r"sha256:[0-9a-f]{64}\Z")
FIELDS = {
    "schema_version",
    "repository",
    "source_sha",
    "image",
    "checks_run_id",
    "checks_run_number",
    "checks_run_attempt",
    "publish_run_id",
    "publish_run_attempt",
}


def validate(value):
    if (
        set(value) != FIELDS
        or type(value["schema_version"]) is not int
        or value["schema_version"] != 1
        or value["repository"] != REPO
        or not SHA.fullmatch(value["source_sha"])
        or not value["image"].startswith(IMAGE + "@")
        or not DIGEST.fullmatch(value["image"].removeprefix(IMAGE + "@"))
    ):
        raise ValueError("Invalid publication receipt")
    for key in (
        "checks_run_id",
        "checks_run_number",
        "checks_run_attempt",
        "publish_run_id",
        "publish_run_attempt",
    ):
        if type(value[key]) is not int or not 0 < value[key] < 2**53:
            raise ValueError("Invalid receipt run identity")
    return value


def create(push_output, env):
    digests = set(re.findall(r"\bdigest: (sha256:[0-9a-f]{64})\b", push_output))
    if len(digests) != 1:
        raise ValueError("Push output must identify exactly one manifest digest")
    sha = env["ITERPREP_SOURCE_SHA"]
    if env["ITERPREP_IMAGE_TAG"] != IMAGE + ":sha-" + sha:
        raise ValueError("Published tag differs from checked source")
    return validate(
        {
            "schema_version": 1,
            "repository": env["GITHUB_REPOSITORY"],
            "source_sha": sha,
            "image": IMAGE + "@" + digests.pop(),
            "checks_run_id": int(env["ITERPREP_CHECKS_RUN_ID"]),
            "checks_run_number": int(env["ITERPREP_CHECKS_RUN_NUMBER"]),
            "checks_run_attempt": int(env["ITERPREP_CHECKS_RUN_ATTEMPT"]),
            "publish_run_id": int(env["GITHUB_RUN_ID"]),
            "publish_run_attempt": int(env["GITHUB_RUN_ATTEMPT"]),
        }
    )


def trusted(run, path, event):
    return (
        run.get("conclusion") == "success"
        and run.get("status") == "completed"
        and run.get("path") == path
        and run.get("event") == event
        and run.get("head_branch") == "main"
        and run.get("head_repository", {}).get("full_name") == REPO
    )


def verify(receipt, published, checked, current_main):
    validate(receipt)
    if (
        not trusted(published, ".github/workflows/publish-backend.yml", "workflow_run")
        or not trusted(checked, ".github/workflows/checks.yml", "push")
        or published["id"] != receipt["publish_run_id"]
        or published["run_attempt"] != receipt["publish_run_attempt"]
        or checked["id"] != receipt["checks_run_id"]
        or checked["run_number"] != receipt["checks_run_number"]
        or checked["run_attempt"] != receipt["checks_run_attempt"]
        or checked["head_sha"] != receipt["source_sha"]
    ):
        raise ValueError("Receipt does not match successful trusted upstream runs")
    # Publish's workflow_run head_sha is NOT necessarily the image source SHA.
    return receipt["source_sha"] == current_main


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_args, **_kwargs):
        return None


class GitHub:
    def __init__(self, token):
        self.token = token
        self.opener = urllib.request.build_opener(NoRedirect)

    def request(self, path, *, archive=False):
        request = urllib.request.Request(
            "https://api.github.com/repos/" + REPO + path,
            headers={
                "Authorization": "Bearer " + self.token,
                "Accept": "application/vnd.github+json",
            },
        )
        try:
            with self.opener.open(request, timeout=30) as response:
                body = response.read(131073)
        except urllib.error.HTTPError as error:
            if not archive or error.code != 302:
                raise ValueError("GitHub metadata access failed") from None
            url = error.headers.get("Location", "")
            host = urllib.parse.urlsplit(url)
            if (
                host.scheme != "https"
                or host.username
                or host.password
                or not host.hostname
                or not host.hostname.endswith((".blob.core.windows.net", ".githubusercontent.com"))
            ):
                raise ValueError("Untrusted artifact download location") from None
            # NEVER forward the GitHub Authorization header to signed blob storage URLs.
            with self.opener.open(urllib.request.Request(url), timeout=30) as response:
                body = response.read(131073)
        if len(body) > 131072:
            raise ValueError("Artifact/API response exceeds bounded size")
        return body if archive else json.loads(body)


def unpack(archive, digest):
    if not DIGEST.fullmatch(digest) or "sha256:" + hashlib.sha256(archive).hexdigest() != digest:
        raise ValueError("Artifact byte checksum mismatch")
    with zipfile.ZipFile(io.BytesIO(archive)) as package:
        files = [v for v in package.infolist() if not v.is_dir()]
        if (
            len(files) != 1
            or files[0].filename != "published-image.json"
            or files[0].file_size > 8192
        ):
            raise ValueError("Unexpected artifact contents")
        return validate(json.loads(package.read(files[0])))


def resolve(event, api):
    if event.get("repository", {}).get("full_name") != REPO:
        raise ValueError("Foreign repository event")
    trigger = event["workflow_run"]
    published = api.request("/actions/runs/" + str(int(trigger["id"])))
    if not trusted(published, ".github/workflows/publish-backend.yml", "workflow_run"):
        raise ValueError("Untrusted publisher completion")
    artifacts = api.request("/actions/runs/" + str(published["id"]) + "/artifacts?per_page=100")
    name = "published-image-" + str(published["run_attempt"])
    matches = [a for a in artifacts["artifacts"] if a["name"] == name and not a["expired"]]
    if len(matches) != 1:
        raise ValueError("Exactly one current-attempt publication artifact is required")
    item = matches[0]
    if item.get("workflow_run", {}).get("id") != published["id"]:
        raise ValueError("Artifact belongs to another workflow run")
    receipt = unpack(
        api.request("/actions/artifacts/" + str(int(item["id"])) + "/zip", archive=True),
        item["digest"],
    )
    checked = api.request("/actions/runs/" + str(receipt["checks_run_id"]))
    main = api.request("/commits/main")["sha"]
    latest = verify(receipt, published, checked, main)
    return {
        "deploy": "true" if latest else "false",
        "image": receipt["image"],
        "digest": receipt["image"].split("@", 1)[1],
        "source_sha": receipt["source_sha"],
        "sequence": str(receipt["checks_run_number"]),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest="command", required=True)
    make = sub.add_parser("create")
    make.add_argument("--push-log", type=Path, required=True)
    make.add_argument("--output", type=Path, required=True)
    sub.add_parser("resolve")
    args = parser.parse_args()
    try:
        if args.command == "create":
            value = create(args.push_log.read_text(), os.environ)
            args.output.parent.mkdir(mode=0o700, exist_ok=True)
            args.output.write_text(json.dumps(value, sort_keys=True) + "\n")
        else:
            event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
            value = resolve(event, GitHub(os.environ["GH_TOKEN"]))
            with Path(os.environ["GITHUB_OUTPUT"]).open("a") as stream:
                for key, result in value.items():
                    stream.write(f"{key}={result}\n")
            print("Publication receipt verified; latest-main=" + value["deploy"])
    except Exception:  # All external errors stay out of CI logs (signed URLs/tokens).
        print("Publication receipt validation FAILED (details suppressed)", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
