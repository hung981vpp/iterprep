# Staging Continuous Deployment — review-only, disabled

PR scope: phase logs, exact-digest handoff, optional Tailscale/OpenSSH CD, restricted sudo
capability, release ordering and isolated rollback tests. No VPS/tailnet/GitHub environment/
secret setting is created or changed here. No auto deployment is enabled. Supabase and
business backend code are unchanged. The operator reported successful real VPS rollout,
manual return to the old image and rollout again with health/three modules PASS on PR #10;
this report is not an independently verified automatic-failure rollback test.

## Gates and exact digest

The chain is Checks (main push) -> Publish backend image -> Deploy staging backend.
The existing publisher still requires successful same-repo main-push Checks. After the
image is tested and pushed privately, it creates a receipt from the digest returned by
that exact docker push. No later SHA-tag lookup is used to choose a deployment image.
The receipt records source SHA, original Checks ID/number/attempt and publish ID/attempt.
Only after post-publish private verification is the small published-image.json uploaded
as published-image-<publish attempt>. It contains no image layers, .env, token or raw context.
This metadata artifact is downloadable in the public repository; never add secrets to it.

CD is opt-in: ITERPREP_CD_ENABLED must equal true. It accepts only successful same-repo
main-branch Publish workflow_run events, not PR/fork/manual dispatch. The resolver fetches
API metadata for both upstream runs, checks their exact paths/events/attempts/identities,
verifies the artifact SHA-256 and bounded single-file ZIP, and compares source SHA with
current main. It does not confuse Publish's default-branch head_sha with image source SHA.
Artifact redirect downloads never forward GITHUB_TOKEN to signed blob storage URLs.
Stale-main receipts are skipped; main is checked again before joining the tailnet.

A separate staging-cd GitHub Environment gates the deploy job. Configure required reviewers,
prevent self-review and allow deployments from main only before enabling. No environment is
provisioned by this PR. The resolve job has contents/actions read; only the approved deploy
job gets id-token:write. Neither job has packages:write or registry credentials. No application
source is copied to the VPS and no git pull/scp/script execution from incoming CI is allowed.

```mermaid
sequenceDiagram
    participant C as Checks
    participant P as Private publisher
    participant D as Disabled-by-default CD
    participant T as Ephemeral CI tailnet node
    participant S as OpenSSH forced command
    participant R as Fixed root capability
    C->>P: Successful checked SHA / run sequence
    P->>P: Build, smoke, push; capture exact digest
    P->>D: Successful run + checksum-bound receipt artifact
    D->>D: Verify publisher + Checks + latest main
    D->>D: Explicit opt-in and Environment approval
    D->>T: Scoped OIDC identity, tag:iterprep-ci-deploy
    T->>S: TCP22; pinned host key; deploy sequence SHA digest
    S->>R: sudo fixed executable, zero argv, bounded JSON stdin
    R->>R: Root-owned tools/config; enabled latch; release watermark + flock
    R->>R: Deploy and verify, or automatic rollback
```

## Tailscale identity and least network access

Prepare a dedicated federated OIDC identity, not a human admin login or reusable broad key:
- Issuer https://token.actions.githubusercontent.com.
- Subject exactly repo:hung981vpp/iterprep:environment:staging-cd, no wildcard.
- Custom claim rules repository=hung981vpp/iterprep, ref=refs/heads/main and
  workflow_ref=hung981vpp/iterprep/.github/workflows/deploy-staging.yml@refs/heads/main.
- Only auth_keys / Auth Keys Write scope and only tag:iterprep-ci-deploy. Do not grant
  policy/device admin scopes or tag ownership of the VPS tag to the CI identity.
- Use the generated audience and client ID. The pinned v4 action obtains a short-lived
  identity token, starts an ephemeral tagged node and logs out in its post action. The
  client version is pinned to 1.104.4; no identity/state cache is shared with PR jobs.

Review deploy/cd/tailscale-policy.example.hujson as an additive fragment, not a complete
replacement policy. It allows only CI tag -> staging VPS tag TCP22. Existing broad *:*
grants can defeat this restriction; audit them and run policy accept/deny tests before
any application. Do not grant the CI tag Tailscale SSH or root access. Standard OpenSSH
must receive these connections; Tailscale SSH interception on the destination must not
bypass sshd ForceCommand. Coordinate any future change with a verified admin recovery
path; this PR does not modify current Tailscale/SSH settings.

## GitHub settings (operator task after review)

| Scope | Name | Purpose |
|---|---|---|
| Repository variable | ITERPREP_CD_ENABLED | Absent/false now; true only after full review/rehearsal |
| Environment variable staging-cd | STAGING_TS_IP | Destination Tailscale IPv4 in 100.64.0.0/10 |
| Environment secret staging-cd | TS_CD_CLIENT_ID | Dedicated OIDC identity client ID |
| Environment secret staging-cd | TS_CD_AUDIENCE | Exact federated audience |
| Environment secret staging-cd | STAGING_SSH_PRIVATE_KEY | New CI-only Ed25519 key, never the admin key |
| Environment secret staging-cd | STAGING_SSH_KNOWN_HOSTS | Pinned alias: iterprep-staging ssh-ed25519 <verified public host key> |

Obtain the host public key/fingerprint through an already trusted VPS console/admin channel;
do not dynamically ssh-keyscan and trust the network response. Client uses StrictHostKeyChecking,
HostKeyAlias, explicit known_hosts, no SSH config/agent, no TTY or forwarding. Key files are
mode 0600 in a short-lived temporary directory, removed afterward. Secrets are not sent as
remote argv/environment. Root's existing Docker login needs only read access to the private
package, stays on the VPS, and is not forwarded from Actions. No OpenAI/R2/Supabase keys
belong in this workflow. These settings have NOT been created or enabled by this task.

## VPS capability setup (not executed)

Use a new iterprep-deploy Unix account, with locked password, no docker/sudo group membership,
a root-controlled empty home and /bin/sh only as the OpenSSH command dispatcher. A nologin
shell would also block the forced command; arbitrary shell requests are denied by ForceCommand,
not by pretending nologin permits the gateway. Existing ubuntu/admin login is separate.

Install only reviewed files through a trusted operator channel, never from an incoming CI
upload or moving main URL:

| Root-owned path | Reviewed file | Mode |
|---|---|---|
| /opt/iterprep-deploy/runtime/deploy.py | deploy/runtime/deploy.py | 0644 |
| /opt/iterprep-deploy/runtime/check_modules.py | deploy/runtime/check_modules.py | 0644 |
| /opt/iterprep-deploy/cd/ssh_gate.py | deploy/cd/ssh_gate.py | 0755 |
| /usr/local/sbin/iterprep-deploy | deploy/cd/root_deploy.py | 0755 |
| /etc/iterprep/deployment.json | deployment.example.json, adapted by root | 0600 |
| /etc/sudoers.d/iterprep-deploy | sudoers.example | 0440 |
| /etc/ssh/sshd_config.d/80-iterprep-deploy.conf | sshd.example.conf, reviewed with existing config | 0644 |
| /etc/ssh/authorized_keys/iterprep-deploy | CI public key only | 0600 |

All tool/parent directories must be root-owned and not writable by CI. Runtime directory,
Compose, .env, existing override and deployment state must be root-owned/non-writable by CI;
keep .env/JSON state private and .deploy-state mode 0700. Existing Ubuntu-owned runtime files
may require an explicitly reviewed ownership adoption; this PR does not change them. Root's
Docker config/CLI/plugin directories must also be protected. Root wrapper refuses unsafe
ownership, symlinks, unknown JSON keys, arbitrary paths/arguments and disabled server config.

The authorized key should have restrict,command="/opt/iterprep-deploy/cd/ssh_gate.py" options.
The sshd Match also sets ForceCommand, disables forwarding/PTY/user rc/password auth, and
uses the root-owned authorized_keys path. Verify the global PermitUserEnvironment default
is no. The sudoers empty argument string is intentional: only the single executable with
ZERO args is allowed. Never permit sudo docker, sudo python, a shell, a wildcard command,
SETENV or writable scripts/config. The Python entrypoint uses -I and a fixed environment;
its only client input is bounded validated release JSON, not runtime paths or flags.
It compiles the checked root-owned source directly instead of trusting a cached bytecode file.

Before any future installation/reload, run visudo -cf on the proposed sudoers file, sshd -t,
and inspect sshd -T -C user=iterprep-deploy,host=staging,addr=<CI-IP> effective Match settings.
Audit all existing sudo/group/SSH rules: a narrow new rule cannot subtract broader privileges.
Preserve an independent working admin session/console. No install/reload/user creation is
performed here. The root server config example enabled=false is a second independent latch;
changing it to true requires a separate explicit operator action after review.

The reviewed Compose must remain isolated: no privileged flag, host mounts/devices/cap_add,
host PID/network, root user or Docker socket. CI release mode rejects these and requires the
image's reviewed appuser/non-root UID. Root-owned Compose selects only the current API service.
Deployment authority necessarily permits restarting that application and choosing a digest
from the private image repository; a stolen deployment key remains sensitive. This is not
an image-signature/remote GitHub-attestation verifier and does not claim a compromised CI key
cannot forge a sequence. Protect/rotate that dedicated key and the gated publisher separately.

## Ordering, replay, recovery and phase logs

Both Actions concurrency (cancel-in-progress=false) and the existing VPS flock serialize
rollouts. The source Checks run_number is the release sequence; Publish completion order is
not used. Under the same VPS lock, cd-watermark.json durably records the highest ACCEPTED
sequence before a pull/replacement. Older releases are rejected before Docker operations,
even after a higher release fails and rolls back. Same sequence with different SHA/digest
conflicts. Exact failed requests may retry; an already successful replay verifies the active
image/health without another pull/replacement. It does not undo an operator manual rollback.
Manual deployments retain their prior behavior; they do not reset the CD watermark.

A pending interrupted deployment is recovered before proceeding, never ignored by replay.
Recovery exits nonzero and requires an explicit retry, with the same immutable receipt.
Do not edit/reset the watermark to force an old CI job through. A legitimate manual rollback
uses the reviewed admin procedure and should first disable automation; later CI uses a newer
approved source commit. Rebuilding the same source run with a different digest conflicts by
design; use a new reviewed main commit rather than silently replacing a release identity.

Logs contain fixed JSON time/stage/status fields only: lock, release_order, container_verify,
http_health, database_modules, pull_image, snapshot, image_config, container_replace, commit,
rollback and deployment outcome. No DSN, resolved Compose config, JWT, SSH key, signed URL or
raw Docker/driver exception is printed. Log-consumer disconnect must not prevent rollback.
Connection loss/cancel does not guarantee the remote command was canceled; never declare
exactly-once remote execution. Query protected state/history before retrying. Existing
SIGTERM/SIGHUP handling, durable journal and locked ordering bound/recover interrupted work.

## Tests and activation boundary

Unit/fault tests cover receipt source/run/attempt binding, old/fork/failed runs, ZIP checksum/
path bounds, token-free artifact redirects, SSH injection/host-key flags, zero-argv sudo,
root-owned capability, disabled latch, out-of-order/replayed/conflicting releases, phase-log
secret canaries and automatic rollback after a simulated post-replacement module failure.
Linux CI retains real process flock/SIGTERM tests. In addition, deployment-scripts runs an isolated
real Docker Compose fixture: the candidate container starts, its synthetic post-switch check
fails, and the tool must restore the old real container image and exact image configuration.
Registry digest lookup and database failures are synthetic in that fixture; actual container
replacement/HTTP/exec/rollback are real. It has no GHCR credentials or live database/network
and cleans up only its generated project/images. It does not deploy to staging.

Default state remains OFF, with no live OIDC/SSH/sudo/CD rehearsal or automatic failure
injection on the VPS. Operator-reported manual live rollout/rollback does not substitute
for those checks. After PR review, separately approve/install/audit the capability, policies,
identity/secrets and environment protections, rehearse safely, and only then consider both
opt-in latches. This PR does not activate them or auto-merge itself.

References:
- https://tailscale.com/docs/integrations/github/github-action
- https://tailscale.com/docs/features/workload-identity-federation
- https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#workflow_run
- https://man.openbsd.org/sshd_config
- https://man7.org/linux/man-pages/man5/sudoers.5.html
