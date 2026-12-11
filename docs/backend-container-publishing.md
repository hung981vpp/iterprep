# Backend image publication

The workflows provide CI/GHCR publication only. No automatic deployment, VPS SSH,
Supabase operation, migration, credential provisioning or Phase 9B integration is added.

## Flow and trust boundary

`Checks` remains the test workflow. Existing backend, native PostgreSQL, database/RLS,
Flutter and research checks run there; the publisher does not repeat them.

For non-main refs, a read-only `backend-image` job waits for those checks, builds the
backend and verifies the container. It cannot publish. For a successful **push to main**,
`Publish backend image` is triggered through `workflow_run`. It additionally verifies the
upstream event, branch, repository and workflow path. PR/fork runs, failed checks, and
workflow_dispatch are not publish triggers. The exact upstream `head_sha` is checked out
with persisted Git credentials disabled. There is no checkout of a moving main branch.
Registry changes in this PR take effect only after review and merge into main.

```mermaid
flowchart LR
    CI[Checks: existing tests] --> OK{success + same repo main push?}
    OK -->|yes| SHA[Checkout checked head_sha]
    SHA --> PRIVATE[Existing iterprep-api-private package is private]
    PRIVATE --> BUILD[Build backend context]
    BUILD --> SMOKE[Non-root startup / HTTP 200 / image validation]
    SMOKE --> LOGIN[Ephemeral GITHUB_TOKEN registry login]
    LOGIN --> PUSH[Push the already-tested local image]
    PUSH --> VERIFY[Verify package visibility is private]
    OK -->|PR / other branch| PR[Container check only; no publication]
```

## Image and dependencies

- Image: `ghcr.io/hung981vpp/iterprep-api-private:sha-<full-40-character-commit-SHA>`.
- No `latest` tag, release tag, VPS update or multi-platform build is added. Hosted Ubuntu
  runners build Linux/amd64 for the current VPS target.
- Docker uses **backend/** as its context. `.dockerignore` allows only Dockerfile,
  pyproject.toml, requirements-ai.lock and application sources, with final exclusions for
  env files, private key formats, credential files and Python cache. Mobile/Admin Web,
  repo-level tmp/, local venvs, private banks and research outputs are outside that context.
- Dockerfile uses `pip install . -c requirements-ai.lock`, matching CI's existing SDK
  constraints, followed by `pip check`. No lock entries are regenerated. The existing
  lock constrains the AI SDK closure, not every runtime/build dependency or base image:
  this is not a claim of byte-reproducible images. Base image/security refreshes can yield
  a different digest on a rerun of the same SHA tag; no immutable-tag guarantee is added.
- OCI source and revision labels identify the repository and checked commit. The same
  local image that passed smoke is pushed; no second build or image artifact upload occurs.

## Container verification

The shared composite action builds once and calls `.github/scripts/check_backend_image.py`.
The checker rejects root execution or baked-in runtime secret/config environment variables.
The container runs with no external network, read-only root filesystem, dropped capabilities,
no-new-privileges and a temporary /tmp. It verifies:

1. Actual HTTP 200 at localhost:8000/health, `status=ok`, `service=iterprep-api`, nonempty version.
2. `pip check`, installed constrained dependency versions and bundled TLS CA.
3. Absence of env/key/credential files and client/test/venv/git directories in /app.

A temporary synthetic .env canary is placed in the build context and must be excluded
from the built image. No real env file, build secret, database credential or external provider is supplied. The container
is always removed after checking. Health is process liveness, not Supabase readiness or an
end-to-end business test. VPS runtime credentials remain a separate staging preparation.

## Private GHCR package

The only publication target is **ghcr.io/hung981vpp/iterprep-api-private**. The old
public iterprep-api registry package is not a destination or fallback. The backend
service/process name remains iterprep-api; this changes only the registry package.

The package must already exist and the metadata must name iterprep-api-private with
visibility=private, before build/login/push and again after push. A 404 is always an
error, as are authentication, permission, network and server failures. The guard does
not create packages, change visibility, alter permissions, delete anything or use a PAT.

Only the gated publisher has `packages: write` and uses short-lived `GITHUB_TOKEN`.
The additional `Checks / ghcr-access` job has only `contents: read` and `packages: read`;
it performs GET metadata through the same guard, without registry login/push or image pull.
It runs only for same-repository PRs, main pushes and manual checks. Fork PRs skip it,
and their image/test jobs keep contents-only tokens. No pull_request_target trigger is used.
The publisher still requires successful Checks from a same-repo main push; a PR (including
a same-repo PR), fork, manual run or failed CI cannot publish.

A public repository does not by itself grant its GITHUB_TOKEN access to this pre-created
private package. In the package settings, Manage Actions access must separately grant
hung981vpp/iterprep the appropriate role. Metadata preflight proves read access only.
Publishing additionally requires Write (or Admin); actual write access is verified only
when the approved main publisher pushes. No dummy version is pushed as a permission probe.
If preflight returns 403/404, publication stays blocked: an operator must check the package
name, private visibility and Actions grant, without changing it to public or using the old
package. This task does not change package settings or grants.

Registry authentication happens after image verification, using password-stdin and an
isolated temporary Docker config, removed on shell exit. No PAT, registry token, OpenAI,
R2 or Supabase secret is passed to Docker build or to the running test container. No image
is uploaded as a downloadable artifact in this public repository.

If an existing package belongs to another workflow/repository, its owner must separately
verify the package is private and grant this repository Actions access. Do not bypass the
visibility check or add a broad personal token to make publication pass. Visibility changes
by a package administrator outside the workflow remain an external control; the pre/post
checks cannot prevent an administrator from changing it later.

## Validation and review boundary

Local: YAML/actionlint, Ruff and isolated visibility-guard tests. Docker Desktop's Linux
engine was unavailable locally, so real container build/health is verified by the PR's
GitHub-hosted `Checks / backend-image` job. The existing full CI runs once per PR update or main push; no separate publisher test
suite runs. Push triggers are limited to main, with pull_request and workflow_dispatch
retained, so feature branch pushes do not duplicate an open PR's complete test run.

Publication to the new private package awaits review, merge and a successful main Checks push.
Read-only repository GITHUB_TOKEN access is checked independently in the PR; this does not
prove Write permission until an approved main publish. No public-package push is used. This PR does not publish from the feature branch
or change the VPS checkout, Compose configuration, Supabase data or application settings.

References:
- https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_run
- https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry
- https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility


## Optional CD digest handoff (disabled preparation)

After push/private verification, the publisher uploads only published-image.json with the
exact push manifest digest, checked source SHA and original Checks/publish run identities.
No image binary or secret is uploaded. The optional Deploy staging backend consumer verifies
these immutable bindings, not a mutable tag lookup; it stays disabled without explicit opt-in
and protected Environment/server setup. See [CD guide](continuous-deployment.md).
