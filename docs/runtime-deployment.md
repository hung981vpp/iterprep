# Manual runtime deployment by image digest

Status: proposed tooling and isolated tests only. No real deployment, VPS inspection,
SSH/Tailscale setup, Supabase operation or business backend change is part of this PR.
The operator reported the current service healthy in ~/apps/iterprep-runtime, project
iterprep, service iterprep-api, using a private GHCR digest. These are input facts, not
independent verification of the VPS or its database connections.

## Files and prerequisites

Copy only the reviewed, version-pinned deploy/runtime/deploy.py and check_modules.py
side by side onto the operator machine/VPS, for example ~/apps/iterprep-tools/runtime/.
The runtime directory needs no Git checkout, monorepo, Flutter code, venv or host pip
installation. Required: Ubuntu/Linux, Python 3.12+, local Unix Docker daemon and Docker
Compose v2 supporting config --format json and up --wait/--wait-timeout/--pull never.
The container image already supplies psycopg, app/core settings/database and its TLS CA.

The existing Docker OS identity must already be able to pull the private package using
read-only registry access. The script never logs in, accepts a registry token, changes
Docker context or configures SSH. Since the reported VPS commands use sudo docker,
use the same approved identity/config consistently. Expand $HOME before sudo and pass
the runtime directory explicitly; sudo's home may otherwise resolve to /root.

The runtime must already have exactly one container for this Compose service, healthy
with all three DB modules usable. The configured current image must be the private GHCR
repository pinned by sha256 digest or a sha-<40 hex> tag, and resolve locally to the actual
running image ID. Baseline failure, ambiguous Compose files, drift, foreign working-dir
labels, a remote Docker endpoint or a local build service aborts before replacement.
No bootstrap, migration, repair of database permissions or first deployment is attempted.

Compose's existing .env/env_file/secret sources stay in place and are not rewritten.
Config JSON is captured privately in memory, never printed or saved as resolved settings.
Do not use shell tracing, cat .env, unrestricted compose config output, or paste raw
Docker/provider errors when diagnosing problems.

## Command (for a separately approved real deployment)

Replace the digest below with the approved image digest; tags and the old public
repository are rejected. These commands are documentation, not executed by CI or this PR.

```bash
sudo python3 "$HOME/apps/iterprep-tools/runtime/deploy.py" \
  'sha256:<64-lowercase-hex-digest>' \
  --runtime-dir "$HOME/apps/iterprep-runtime" \
  --project-name iterprep
```

A full ghcr.io/hung981vpp/iterprep-api-private@sha256:<digest> is also accepted. If omitted,
--compose-file auto-detects exactly one of compose.yaml, compose.yml, docker-compose.yaml,
docker-compose.yml. Use --compose-file explicitly if the directory is ambiguous. Service
defaults to iterprep-api; --service changes the Compose service key, not the health DTO.
--check-timeout defaults to 120 seconds (10..600 allowed); pulling is capped at 600 seconds.

Review/copy these two scripts through an authenticated channel or from an approved pinned
source revision; never run a moving raw main URL as root. This PR does not install tools,
create registry credentials, modify a runtime directory or execute the command above.

## Image configuration and deployment phases

The script manages only runtime/compose.override.yaml, containing JSON-compatible YAML:

```json
{"services":{"iterprep-api":{"image":"ghcr.io/hung981vpp/iterprep-api-private@sha256:<digest>"}}}
```

This is intentionally image-only. It refuses pre-existing overrides with other keys, YAML
that is not this managed JSON form, symlinks, or competing Compose override filenames.
It never overwrites the base Compose file or .env. Standard compose.yaml discovery also
loads compose.override.yaml. The script always passes both files explicitly. If operators
use custom -f commands later, they must include this override, or they can revert the image:

```bash
cd ~/apps/iterprep-runtime
sudo docker compose -p iterprep -f compose.yaml -f compose.override.yaml ps
```

Use the actual base filename. With the standard auto-discovered Compose files, plain
docker compose ps continues to show the active container. Do not run manual up/edit/prune
in parallel: the lock coordinates this tool, not unrelated root/Docker operators.

1. Acquire a nonblocking exclusive flock on .deploy-state/deployment.lock. Do not delete
   or replace this lock file while a deployment can be running. It is released when the
   process exits; children do not inherit the descriptor. A second deployment exits 75.
2. If a pending journal exists, recover the interrupted deployment first, verify the old
   version and exit 3. It does not silently proceed to deploy a new image after recovery.
3. Validate the local daemon, effective Compose project/service/working directory, current
   cached image identity, existing container health, HTTP health and all three DB modules.
4. Pull only the requested private digest and verify its RepoDigests, Linux platform and
   matching architecture. A pull failure leaves the old container/config in place.
5. Reject base/resolved config drift during preparation. Durably write pending.json with
   previous image reference/ID, candidate reference/ID, timestamp, base-file SHA-256 and
   exact image-only override bytes (or its previous absence). No secrets/env are stored.
6. Atomically replace the image override. Compose up recreates only this service using
   --no-deps --no-build --pull never --force-recreate --wait; Caddy/other services are not
   brought down or removed. This is a single-container replacement with possible downtime,
   not a zero-downtime or blue/green strategy.
7. Confirm the running container's image ID and healthy state, actual HTTP 200 /health JSON,
   and three real module connections using the newly started container's environment.
8. Record SUCCEEDED in protected .deploy-state/<deployment-id>.json and clear pending.
   Prior images are not pruned or retagged; history is not deleted automatically.

## Module checks

The script sends check_modules.py to docker exec stdin, with no host env/credential values
in argv. Inside the running image it reuses Settings and _check_module_connection. It checks
identity, learning and content only, through their existing dedicated database logins.
Each connection forces sslmode=verify-full with the existing CA, startup read-only mode,
connect/statement timeouts, BEGIN READ ONLY, fixed SET LOCAL ROLE, catalog/identity checks
and SELECT 1 FROM a fixed module table LIMIT 0, then ROLLBACK even on failure. It does not
fetch personal data, issue business mutations, call providers or use the other four roles.

Health is process liveness. LIMIT 0 proves SELECT permission and module connectivity,
not learner ownership/RLS semantics or end-to-end business readiness. It never upgrades
roles, rotates passwords, applies migrations or uses postgres/service_role as fallback.

## Failure, rollback and interruption

After a journal is durable, a pull-independent switching/health/module failure or handled
SIGINT/SIGTERM triggers rollback. First restore the exact image override bytes, or remove
it if it did not exist. Verify the restored effective image reference still resolves to
the saved previous local image ID; then recreate the old service with --pull never and
re-run healthy-state, HTTP and all module checks. Record ROLLED_BACK only after verification.
The old container can have a new container ID; its image and persistent image configuration
match the saved version. No app/DB data rollback or schema downgrade is attempted.

SIGKILL, power loss or host/Docker failure cannot be caught synchronously. pending.json
remains the recovery anchor. The next tool invocation automatically attempts rollback
before any new pull. To recover without supplying a new image:

```bash
sudo python3 "$HOME/apps/iterprep-tools/runtime/deploy.py" \
  --runtime-dir "$HOME/apps/iterprep-runtime" --project-name iterprep --recover
```

Recovery rejects a different Compose file/project/service. If old images were pruned,
base config was changed, storage is failing, credentials/sources changed outside the tool,
Docker is unavailable, or the database outage also affects the old image, automatic
recovery may fail. It exits 4 rather than claiming rollback succeeded. Inspect protected
state/history and reconcile through a separate operator recovery procedure. Do not clear
pending, relax DB/TLS checks or deploy again blindly. Keep previous local images available.

Exit codes: 0 success/no recovery needed; 2 preflight/tool stop; 3 deployment failed but
previous version verified or an interrupted deployment recovered; 4 rollback/recovery
failed; 75 another deployment is running. Failures suppress raw Docker/driver/settings
output because it may contain secrets. Inspect privately; do not paste resolved config.

## Tests and verification boundary

Run python -m unittest discover -s deploy/tests -v. Tests inject a fake Docker runner and
fake psycopg/app modules with synthetic secret canaries. They exercise success, invalid
image/public repo, pull/partial-up/HTTP/module failure, exact config restoration, replayed
journal recovery, drift, remote endpoints, missing config, identity/TLS failure, and no
secret leakage. Linux CI additionally runs a real two-process flock contention/release
test and POSIX filesystem checks; Windows skips those native cases and uses filesystem/
lock shims for orchestration. None of these tests access a real registry, VPS or database.

The CI job named deployment-scripts is test-only with contents:read. It has no remote
credentials, SSH/Tailscale, production environment, deployment event or docker compose up
against a real stack. The existing full backend/database/client CI remains unchanged.
Actual production Docker replacement, real VPS DB module checks, registry authentication
and rollback under a real outage remain NOT_RUN until an operator authorizes a rehearsal.

References:
- https://docs.docker.com/reference/cli/docker/compose/up/
- https://docs.docker.com/compose/how-tos/multiple-compose-files/merge/
- https://docs.python.org/3/library/fcntl.html


## Optional CD integration

The manual workflow remains available. The separately reviewed CD preparation adds fixed
phase logs and a release identity argument used only by a root-owned restricted capability.
Its ordering watermark does not permit old CI jobs to overwrite a newer accepted release,
and does not reset on rollback. This preparation enables no live deployment or remote shell.
See [CD permissions and activation guide](continuous-deployment.md).
