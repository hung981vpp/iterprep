# Question Bank / Research importer

Current primary candidate bank: **Muse v0.3.2**, selected by the operator. Historical
Codex v0.3 additions are not the primary bank. See [reception and metadata](question-bank-muse-v032.md).

The code is local and the Question Bank migrations have NOT been applied to Supabase Cloud. No bank,
expert approval, IRT parameter, learner result or framework publication is created on Cloud.

## Architecture and migration

`backend/app/questions/` owns question authoring, revisions, reviews and import. It reuses
the existing restricted Content pool, current DB role checks, transaction-local actor,
RLS, no-store responses, receipts and audit. Router has no SQL. Admin feature has separate
domain, data adapter, providers/commands and presentation, using the existing design system.

Migration `20261210032224_question_bank_authoring.sql` adds two private, RLS-protected,
append-only import provenance/receipt tables, question revision/scope/metadata, and URL
bibliography alongside existing `question_sources` chunk references. Existing chunk
inserts/joins keep working and the composite uniqueness constraint remains. The source
primary key becomes UUID `id`; callers that introspect the old PK must be updated.
Existing questions retain OPERATIONAL scope and internal AI-run FK behavior. AI question
provenance is an exclusive internal ai_run OR external batch, never a fake ai_run.
External candidates require RESEARCH scope and cannot be promoted by editing a flag.
A dedicated assessment-candidate trigger rejects RESEARCH even if parameters are present.
URL bibliography does not qualify as an active RAG chunk for AI practice readiness.

Question import artifacts have immutable version/hash identity; the same hash cannot be
registered under another package name. Unchanged external items are reused across releases;
changed content creates a new question version. Family UUID is deterministic within the
package namespace and is stable across versions. No semantic deduplication claim is made
solely from hashes: family and content review remain necessary.

No parameter-authoring API is added. Existing parameters are visible read-only to authorized
editors. No scoring, AI Agent or GACAT is implemented in this phase. Pilot collection is
specified separately in [pilot-study-design.md](pilot-study-design.md), not executed.

## HTTP contract

All paths start `/v1/admin/questions`, with verified Supabase bearer. An active expert or
admin can read; expert alone creates an EXPERT-origin manual question or records review.
Admin may edit/clone existing drafts, submit/retire and import external AI candidates.
Learner/LOCKED/revoked users cannot read bank keys. All writes need an Idempotency-Key UUID.

| Method/path | Behavior |
| --- | --- |
| GET / | Filters search, skill_id, technology, level, status, question_key; UUID cursor; limit 1–100 |
| GET /{id} | Private detail with key/explanations, references, reviews, parameters and version history |
| POST / | Create unreviewed manual draft; author from current identity; family_key UUID |
| PUT /{id} | Replace DRAFT/REVISE content and sources, expected_revision required |
| POST /{id}/clone | New DRAFT version, same family/provenance; no reviews or parameters copied |
| POST /{id}/submit | DRAFT/REVISE to IN_REVIEW; references and active taxonomy required |
| POST /{id}/reviews | Expert records APPROVE/REJECT/REVISE, reason, rubric and expected_revision |
| POST /{id}/retire | Irreversible retirement, preserves content/history |

List summaries exclude keys/explanations. Detail is admin-only. No learner question/answer
endpoint is added. UI routes `/questions`, `/questions/new`, `/questions/:id`, edit and
`/reviews` are behind the existing AccessGate. Client role visibility never grants permission.

Submitting freezes content/references. Approval requires explicit confirmation of key,
source and family. Review history is append-only; approved content is immutable and must
be cloned for edits. APPROVED/VALID means content reviewed, not calibrated or assessment-ready.
Expected revision conflicts preserve the form. Receipt replays do not duplicate writes/reviews;
Admin reads current detail after acknowledgement rather than displaying an old receipt snapshot.

## Private importer

Keep the real JSON/CSV and answer-containing reports outside Git. `/output/research/`,
`/private/`, canonical bank filenames and `/tmp/` are ignored. Only fixtures are public tests.
The importer accepts a private manifest with package_name, version (0.2.1, historical 0.3, or Muse 0.3.2),
question_file, SHA-256, item_count and data_class=AI_AUTHORED_CANDIDATE. The superseded v0.2
hash is rejected. v0.2.1 expects 48 candidates; 0.3 and 0.3.2 expect 72, six skills and 48 families.
For the current primary bank, use the Muse manifest/namespace rather than the Codex manifest.
Source content_version/revision_history are optional and never inferred from package version.
The source_payload receipt stores supplied fields exactly as JSON values, including absence.
Legacy receipts remain NULL; migration does not fabricate their unavailable source snapshots.

```powershell
backend/.venv/Scripts/python.exe scripts/import_questions.py <private-manifest.json> --report <private-report.json>
```

Default performs schema/hash/ID/key/source/mapping checks WITHOUT opening any DB.
`database_checked=false` is explicit. A DB preview/write needs `--actor <uuid>` and
an explicit `ITERPREP_IMPORT_DATABASE_URL` pointing to a LOCAL database with the migration
and dedicated tn_content_api login; it never loads backend/.env. Remote hosts are rejected.
`--database-check` executes the import then rolls it back. `--apply` is the separate commit
switch; the two modes are mutually exclusive. Loopback is pinned explicitly, including when
libpq environment variables are set; routing overrides in URI query parameters are rejected. Neither automatically approves, creates IRT parameters or publishes frameworks.

All rows, source references, batch/item receipts and audit commit together or roll back.
Reports contain IDs/hashes/counts/errors, never question keys. Input provenance remains
AI_AUTHORED_CANDIDATE; DB status starts DRAFT. No synthetic expert or participant is inserted
by the importer. Local tests create clearly marked disposable fixtures only.

## Deployment boundary

Review migration and backups in the usual deployment process before applying it to a hosted
project. This phase does not grant permission to run it on Cloud. Existing APIs and published
frameworks are not modified by importer. Live Admin usage of new endpoints requires the DB
migration; until deployed, new queries against the old schema return a controlled 503.

The historical Codex v0.3 ZIP remains a private candidate package with all 72 items UNREVIEWED,
null IRT parameters, untouched 48-item corrected baseline, 24 new families and explicit QA
limitations. Technical checks and references are evidence for editing, not expert approvals.

## General manifest schema (Phase 4)

New manifests use schema_version=1, source_format=external_ai_candidate_json_v1,
package_version (an arbitrary release label), package_name, question_file, sha256,
item_count, family_count and data_class=AI_AUTHORED_CANDIDATE. Counts must match
the payload; no fixed size or six-skill/equal-coverage rule is built into the schema.
An optional coverage object supplies required_skills and min_per_skill/max_per_skill
for a particular bank. Skill codes still resolve through the reviewed mapping.

Legacy manifests using version are handled by an explicit legacy-v1 adapter; their
original manifest and namespace/provenance are retained. Missing legacy family_count
is computed from validated items with an explicit adapter marker; a supplied count
must match. Unknown schema/source formats fail. The repository version alias remains
compatible with existing receipts, locks and batch identity. No raw Muse item is changed.

Superseded v0.2 is rejected by both raw artifact hash and canonical base-content hash,
independent of package name/version, JSON whitespace, item order or added metadata.
This is a source fingerprint denylist, not a claim to detect arbitrary semantic edits.

The optional projection.technologies list explicitly selects existing operational codes;
its default preserves the prior Python-track behavior. Source technology labels remain
verbatim in receipts and are never auto-created as taxonomy. Unknown/inactive operational
codes fail the repository transaction. This source format still describes Vietnamese
four-choice AI candidates; other item formats require a supported source decoder.

## Operational replay contract (final review)

Batch provenance now records a server-computed import_contract: decoder/schema/source,
projection, class/scope/level, relevant skill mapping and protected provenance/lineage.
Same package release/hash with a changed contract fails with 409 import_operational_conflict
before any replay/mutation, in both preview/apply. Caller-supplied contract is ignored.
Descriptions/notes/title are not operational and do not overwrite the original batch.
Legacy/modern wrappers with identical semantics replay normally. Validation counts/coverage
are rerun but do not change projected rows. Pre-contract batches use their saved manifest
and persisted receipt/question skill mapping; ambiguous/missing evidence fails closed.
No contract backfill or migration. See [final review](phase4-final-review.md) for tests
and the exact protected/descriptive metadata distinction.
