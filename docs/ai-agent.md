# AI Agent — Phase 8

Một bounded LangGraph workflow trong modular monolith FastAPI; không multi-agent,
không cấp LLM tool/DB/code execution hoặc quyền thay đổi năng lực. Phase 4–7 engines,
Assessment Service, GACAT formula/weights giữ nguyên. Chỉ INITIAL assessment đã công
bố kết quả hợp lệ mới được dùng làm personalized context. Không deployment Cloud/VPS.

## Contracts và data minimization

`POST /v1/ai/runs` nhận goal_id, assessment_id, kind PLAN/GENERATE, skill_id (GENERATE),
objective và practice_difficulty. Idempotency-Key UUID bắt buộc. Extra fields bị từ chối;
learner không chọn model, policy, quota, lease, theta, prior, calibration hoặc synthetic mode.
`GET /v1/ai/runs/{id}` trả owner-safe job DTO. Không worker/claim/finalize HTTP endpoint.
Locked user/IDOR bị chặn trong DB transaction, không tin role từ user metadata.

`learning/context.py` đọc completed CALIBRATED assessment/results, publication_eligible,
MET/BELOW với theta/SD thực, exact framework/scale snapshot và live evidence predicate.
Framework của current goal phải PUBLISHED. Thiếu evidence trả readiness/domain error,
không biến prior thành năng lực đã đo hoặc tự mở personalized plan. Gap = max(0,target-theta),
priority = published weight × gap; prerequisite topo order có deterministic tie-break.
Chỉ qualified/publication-eligible misconception IDs/model IDs được đưa vào context,
không dùng distractor label ứng viên làm diagnosis. Chưa có progress hợp lệ thì không
sinh progress giả hoặc sửa historical assessment.

Provider chỉ nhận scope/skills/gap/SD/targets/evidence counts/qualified IDs/prerequisites,
request objective và retrieved chunks. Không owner/goal/assessment ID, email/tên/avatar,
JWT, credentials, private bank, selected assessment options, keys hoặc raw posterior.
Các framework/skill ID không phải PII được giữ để validate output. Raw request/context
được lưu riêng trong private ai_runs theo ownership RLS, không public log/artifact.

## Bounded graph

```mermaid
flowchart TD
  A[Validate server context + deadline] --> B[Deterministic need priority]
  B --> C[Retrieve ACTIVE scoped knowledge]
  C -->|Source available| D[OpenAI structured output, no tools]
  C -->|No source / provider failure| F[Fallback or explicit failure]
  C -->|Corrupt retrieval / DB error| X[Fail closed]
  D --> E[Deterministic schema + scope + citations]
  D -->|Retryable error, attempts remain| D
  E -->|Invalid, attempts remain| D
  E -->|Exhausted| F
  E -->|Valid structure| G[Finalize candidate / internal DRAFT plan]
  F --> H[Revalidate sources, lease and evidence]
  G --> H
  H --> I[Atomic result + audit, no measurement writes]
```

`agents/graph.py` dùng StateGraph với state tường minh: context/request, sources, output,
status/error, attempts, usage, validation, trace. Các edge do deterministic code điều khiển,
LLM không chọn node hoặc tool. Deadline monotonic, per-call timeout, max_attempts và
recursion_limit hữu hạn. Không SDK auto-retry; graph chỉ retry lỗi có phân loại trong
budget. LangSmith tracing bị tắt trong invocation, không xuất raw context sang telemetry.
Graph không giữ database transaction. Corrupt DB/model/context khác với thiếu nguồn.

## OpenAI adapter và dependency

- OpenAI **3.66.0**, LangGraph **1.3.1**, boto3 **1.44.22**, Python verified **3.13**;
  project requires Python >=3.12. Không thêm broker/vector DB/service khác.
- Đã kiểm PyPI metadata, non-yanked releases, SDK signatures/docs và pip resolution/check
  với NumPy/SciPy/Pydantic hiện có; chọn vì hỗ trợ API cần dùng và tương thích, không vì
  quảng cáo model/version mới. `requirements-ai.lock` cố định closure 46 SDK dependencies
  được giải trên môi trường dev; CI kiểm lại trên Linux/Python 3.13.
- `OpenAI(max_retries=0)`; Responses parse với Pydantic, explicit model/max_output_tokens,
  timeout, `store=False`, `tools=[]`. Embeddings explicit model/dimensions, count/index/norm
  validation. Không cấu hình model production mặc định trong code.
- Wire question dùng named option annotation records thay vì arbitrary dict keys để mọi
  object strict có additionalProperties=false/all fields required. Sau parse mới chuyển
  sang map option-ID nội bộ. Mock HTTP transport kiểm request thực của SDK; không có API
  call thật trong tests. Refusal/incomplete/schema/rate-limit/quota/timeout phân loại rõ.
- Usage token thực được lưu nếu có; timeout/crash không điền usage/chi phí giả. Giá token
  không hardcode. SDK request_id không lộ vào learner DTO.

Official references verified 10/12/2026: [OpenAI Structured Outputs](https://developers.openai.com/api/docs/guides/structured-outputs),
[embeddings](https://developers.openai.com/api/docs/guides/embeddings),
[LangGraph Graph API](https://docs.langchain.com/oss/python/langgraph/graph-api).
Schema adherence không chứng minh semantic correctness; vẫn cần business guards/expert review.

## Draft plan và generation

PLAN sinh `PlanDraft(schema_version=1,summary,tasks[])`: exact skill, STUDY/PRACTICE,
title/content/reason/completion criteria/citations. Validator kiểm skills/citations và
prerequisite order nếu hai skill cùng có trong draft. Persist trong immutable ai_runs
`result_ref` với type PLAN_DRAFT/status DRAFT. Đây là internal Phase 9 contract được chọn
thay vì cấp tn_agents quyền ghi learning_plans/tasks của tn_learning. Không tự ACTIVE,
không sửa plan đang dùng, không fake progress. Phase 9 sẽ import/confirm qua Learning.

GENERATE nhận skill/objective/level/technology/practice difficulty và active source evidence;
LLM chỉ sinh candidate. Atomic terminal run + narrow DB sink tạo question_versions origin AI,
ai_run_id thật, source links, stable run-owned question/family ID, revision 1, review DRAFT /
validation DRAFT. difficulty_hint numeric và IRT parameters vẫn null; hint dạng nhãn nằm
trong authoring_meta. Không PRACTICE_READY, APPROVED hoặc CALIBRATED tự động. Learner DTO
chỉ nhận candidate ID/status/needs-review, không nhận key/explanation/stem chưa được phép.

## Fallback

Provider timeout/rate-limit/quota, invalid output hoặc no-source được phân loại. Nếu đã có
nguồn phù hợp thì trả GENERAL_STUDY_RESOURCES, personalized=false và nguồn đã được revalidate;
không sinh giả câu hỏi hay measured gap mới. Nếu không có nguồn hợp lệ thì FAILED với reason.
Không cấp câu practice sẵn nếu chưa có đầy đủ issuance/exposure contract. Đây là nhánh ôn
tổng quát được cho phép, không coi là personalized plan đã hoàn chỉnh. Generation/DB corruption
không được biến thành một câu có đáp án đoán. Active learning session/plan không bị xóa.

## Cấu hình và runtime

Runtime chỉ được dựng khi có dedicated AGENTS_DATABASE_URL, OpenAI key, activated server
operation config và compatible embedding registry; RAG ingestion còn cần R2 config. DSN
bắt buộc tn_agents_api/tn_rag_api, TLS verify-full, restricted NOINHERIT/NOBYPASSRLS role.
Migrations chỉ tạo NOLOGIN entrypoints, không password hoặc tự connect Cloud. Không runtime
switch bật fake provider; constructor allow_test chỉ dùng fixture cô lập.

Từ backend directory, operator được cấp budget mới chạy một job bằng:

```powershell
.venv/Scripts/python.exe ../scripts/ai_worker.py --owner <trusted-owner-uuid> --allow-live-provider-cost
```

Flag này là guard thao tác của CLI, không tự cấp budget hoặc thay policy; cần authorization
thật ngoài code. Worker claim owner-scoped để giữ RLS, không quét mọi learner bằng service_role.
Chưa scheduler daemon/global owner dispatcher; không tự bật job hay gọi OpenAI trong nhiệm vụ.
Live OpenAI/R2 integration: **NOT_RUN**, không có budget/resource authorization cho smoke thật.

Xem [job lifecycle](ai-job-lifecycle.md), [RAG](rag-pipeline.md),
[validation/rubric](ai-validation.md), [handoff](phase8-handoff.md).


## Phase 8 final-review safeguards

The worker now validates the frozen owner/goal/assessment context, operation-config identity,
policy and embedding registry at claim **and immediately before external execution**. Jobs
already invalid at either check never invoke embeddings/generation. The provider graph is
unchanged; external requests run outside all DB transactions/locks. Policy retirement and
result finalization share a transaction fence; requests already sent cannot be retracted.

Known exact duplicate persistence is a terminal FAILED outcome with recorded usage/audit,
not an implicit retry or a lingering RUNNING job. Other sink, invariant, audit and stale-lease
failures remain transactional failures. Current read projections hide stale content without
rewriting historical terminal results or immutable receipts.

See [lifecycle and future-consumption requirements](ai-job-lifecycle.md#final-review-revocation-boundary)
and [final review handoff](phase8-final-review.md). A stored DRAFT is not an active learning
plan or practice-ready question. Production scheduling/locked-owner expiry cleanup and
independent ingestion quotas remain required before live enablement; Phase 9 consumption
must revalidate current evidence/context/source/provenance atomically. Live OpenAI/R2 remain
NOT_RUN and no expert/IRT/model approval is created by these tests.
