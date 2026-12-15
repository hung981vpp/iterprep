# Phase 9B.0A-A2 review handoff

Review pending. This is A2 only, dependent on accepted/merged A1 PR #15.

## Changes

- Six private RLS tables; immutable signed registry/provider/credential revisions.
- Exact local migration: `20261211142752_ai_provider_configuration.sql`.
- Nullable environment/provider/budget bindings on operation_configs and nullable
  receipt integrity-key version preserve legacy rows. No RAG index placeholders.
- AES-256-GCM DEK/KEK envelopes and destination AAD, HMAC receipts/cursors/previews,
  separate Ed25519 operator trust, narrow rewrap/read commands.
- Dedicated management/operator NOLOGIN identities and non-bypass function owners.
- Bootstrap without an ACTIVE operation config; bounded test intent/reservations,
  terminal cancellation and bounded expiry. Execution and live verification blocked.
- Admin-only management/history/current/readiness/impact APIs, strict safe responses,
  bounded secret input, atomic audit/idempotency and config activation fence.
- Direct cryptography 51.0.1 runtime pin, local operator CLI, placeholder env settings.

## Validation

Local A2 focused regression: 51 PASS / 0 FAIL / 0 SKIP. Database/invariants/RLS:
63 PASS / 0 FAIL / 0 SKIP. Ruff check and format check pass over the backend and
related scripts with backend/pyproject.toml. Full backend/native/socket regression
results for the final immutable HEAD are supplied in the PR and handoff manifest;
those external records avoid a self-referential source/commit hash.

Synthetic fixtures use no real credentials, question bank, learner data, provider
access or approval. Final acceptance uses CI's isolated native PostgreSQL service;
local Windows does not claim native concurrency verification.
Native concurrency is run by the existing isolated PostgreSQL CI service with real
restricted connections; PGlite is separately labeled and cannot verify concurrency.

Added controlled cases: same-receipt two-connection replay, policy CAS one winner,
quota reservation one winner, both retirement/admission orders and consistent read
snapshot. Coordination observes the actual PostgreSQL advisory wait queue, not a
cached pg_stat_activity backend listing. A dedicated PT429 SQLSTATE distinguishes
known test-budget exhaustion from audit/invariant/database failures; audit failure
rolls back and returns an unavailable error, never a false quota or success.
Existing Phase 4-9A and A1 assertions are preserved. Database table-count
assertions change from 35 to 41 with explicit new-table/RLS checks, not looser bounds.

## Rollback and remaining gates

See [security, schema, API, operator and rollback contract](ai-provider-configuration.md).
Keep encrypted history and integrity/KEK versions during application rollback; no
Cloud schema rollback/reset or login provisioning is authorized by this task.

A3/A4/A5/A6 remain unavailable. Live Xingchi Responses gpt-6-luna compatibility,
authentication/backend permissions, semantic quality and live embedding/R2 tests are
NOT_RUN. No synthetic result can verify an operational provider. Existing legacy
routing, LangGraph, quotas and learning recovery remain unchanged. Stop at Draft PR;
no merge, production activation, deployment or next milestone.


## Review follow-up F01-F04

See [follow-up evidence and test map](phase9b0a-a2-review.md) and the appended
[implementation contract](ai-provider-configuration.md#a2-review-follow-up-f01-f04).
The baseline counts above belong to the earlier reviewed HEAD; final follow-up
counts and exact tested SHA are attached to PR #16 and a new evidence manifest.
Earlier archives, research outputs and approved assertions are preserved.
