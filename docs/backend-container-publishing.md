# Backend image publication

This change proposes CI/GHCR publication only. No automatic deployment, VPS SSH,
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
The publisher workflow starts working only after this PR is reviewed and merged into main.

```mermaid
flowchart LR
    CI[Checks: existing tests] --> OK{success + same repo main push?}
    OK -->|yes| SHA[Checkout checked head_sha]
    SHA --> PRIVATE[Existing GHCR package private or not created]
    PRIVATE --> BUILD[Build backend context]
    BUILD --> SMOKE[Non-root startup / HTTP 200 / image validation]
    SMOKE --> LOGIN[Ephemeral GITHUB_TOKEN registry login]
    LOGIN --> PUSH[Push the already-tested local image]
    PUSH --> VERIFY[Verify package visibility is private]
    OK -->|PR / other branch| PR[Container check only; no publication]
```

## Image and dependencies

- Image: `ghcr.io/hung981vpp/iterprep-api:sha-<full-40-character-commit-SHA>`.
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

Only the publisher has `packages: write`; it uses the short-lived `GITHUB_TOKEN`. New GHCR
packages default to private, independently of the public repository's visibility. Before
publishing, the API guard refuses any existing public/internal package or package linked to
another repository. Authentication/permission/network/server errors fail closed. A 404 is
allowed only before first publication. After push, metadata must explicitly report private.
The workflow does not change visibility or delete a package if verification fails.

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

Actual GHCR publish/login/private visibility after creation remain pending until review,
merge and a successful main Checks push. This PR does not publish from the feature branch
or change the VPS checkout, Compose configuration, Supabase data or application settings.

References:
- https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_run
- https://docs.github.com/en/packages/working-with-a-github-packages-registry/working-with-the-container-registry
- https://docs.github.com/en/packages/learn-github-packages/configuring-a-packages-access-control-and-visibility
