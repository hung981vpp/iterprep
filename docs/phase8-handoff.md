# Phase 8 handoff — AI Agent & RAG

Ngày 10/12/2026. Branch **feat/ai-agent-rag**, PR [#6](https://github.com/hung981vpp/iterprep/pull/6) Draft, chỉ bàn giao để review. Chưa merge, không bắt đầu Phase 9.

## Git và scope

PR #5 exact accepted HEAD **d28a5004e7801afacd6aba5c700aef7e405b70fa** đã kiểm CI/CLEAN/MERGEABLE/workflow/deployments, chuyển Ready rồi merge bằng merge commit **bbdc7c3b0018c6115443dc5344b7d40a85ae6872**. Main local đồng bộ; branch mới bắt đầu từ merge này. Không force push/rewrite/xóa branch/file người dùng.

Các commit chức năng riêng: `fcd93fd` Agent/RAG/source/queue/candidate; `42a4987` evaluation; `34b4758` narrow deferred-constraint finalization/media binding; `71158ae` recoverable attempt leases; `2d86110` valid existing progress; `ba21b54` malformed-generation evaluation; `37b4a02` native fixture source isolation. HEAD cuối/CI ở PR #6 và manifest bàn giao, không hardcode self-reference SHA vào file được commit.

Không thay Rasch/EAP, binary Bayes, GACAT formula/weights, Assessment Service hoặc Muse. Không active config/framework/approval/calibration thật, không Cloud migration/VPS deployment. Dữ liệu test là fixture tổng hợp cô lập.

## Đã hiện thực

- Một bounded StateGraph: validate context → analyze needs → retrieve → structured generation → deterministic validation → bounded retry/fallback/finalize. Không LLM tools, không trực tiếp ghi DB/chạy code/quyết định năng lực.
- OpenAI Responses/embedding adapter và deterministic fake; strict wire schemas, SDK mock HTTP serialization test, no tools/store/SDK auto-retry, bounded timeout/max tokens. LangSmith tracing disabled.
- R2 S3-compatible adapter/private server-owned keys/conditional create/checksum/type/size; MemoryStorage/test client. Không tạo bucket hoặc expose source URL.
- Expert-only text/Markdown ingestion, deterministic chunk identity/locator/hash, model/dimension registry, atomic chunks+READY và explicit activation. Same receipt retry không nhân bản; failure rollback, bound media immutable.
- pgvector cosine retrieval scoped skill/framework/level/technology/ACTIVE source/exact embedding model, top-k/relevance policy tường minh, no-source khác provider/DB/config failure. Source validity rechecked at commit/read with withdrawal fence.
- Published-evidence context: goal/framework/scale, measured skill results/gaps, qualified fingerprint-bound hypothesis metadata, prerequisites và existing ACTIVE-plan progress counts cùng assessment. Không prior/raw posterior/private bank/PII/key/token tới provider.
- ai_runs owner-scoped idempotent queue, SKIP LOCKED lease/token/claim count/deadline, real pre-deadline crash recovery, stale-worker/terminal guards. Không transaction hoặc advisory lock qua provider call.
- Reservation riêng với conservative rolling-window user/global units/job quota. Charge all jobs in window kể cả terminal; known tokens và unknown cost/crash usage được phân biệt. Không exactly-once provider-invocation claim.
- PLAN output là internal DRAFT contract cho Phase 9, không ghi tn_learning-owned plan tables hoặc tự ACTIVE. GENERATE lưu question_versions AI candidate DRAFT + ai_run_id/source links, numeric difficulty/IRT null; semantic correctness UNKNOWN, không tự PRACTICE_READY/APPROVED/CALIBRATED.
- Fallback chỉ nguồn học tổng quát hợp lệ, personalized=false; không có nguồn thì FAILED. Không xóa active plan/session hoặc fake câu hỏi/năng lực.

## Kiểm thử thực tế

Baseline Phase 7: **538 backend PASS**, gồm **45 native PostgreSQL**, **47 database/RLS PASS**.

Full local cuối **556 PASS / 0 FAIL / 52 native SKIP**, 285.08s. Database invariants/RLS
**50 PASS / 0 FAIL / 0 SKIP**. Full suite không bị bỏ test; native chỉ chạy thật ở CI.
Bộ focused malformed-schema/evaluation **37 PASS**; real ingestion-failure retry/media guards
**4 PASS**. pip check: no broken requirements. Không có warning Starlette/httpx cũ sau khi
SDK dependency closure cung cấp httpx2; không thay assertion để che warning.

[CI source 37b4a02](https://github.com/hung981vpp/iterprep/actions/runs/48547456691): **607 backend PASS /
0 FAIL / 0 SKIP**, 399.65s, trong đó **52 native PostgreSQL PASS** (45 regressions đã nghiệm thu +
7 ca Phase 8). DB/RLS **50 PASS**; Ruff, Mobile/Admin và Rasch/Bayes/GACAT/AI-RAG smoke đều PASS.
Sau source CI có thêm một failed-ingestion same-receipt retry test đã PASS local, nên full local
556 + 52 native = 608 collected. Kết quả full CI của HEAD bàn giao được xác minh riêng tại PR #6
và `evidence/ci-final-status.json` trong gói bằng chứng; không suy thành PASS từ arithmetic này.

Ruff scope gồm toàn backend, simulation/evaluation/tools và hai CLI import_questions/ai_worker. Dependency resolution/imports/pip check đã thực hiện; OpenAI/LangGraph/boto3 pinned 3.66.0/1.3.1/1.44.22, 46 transitive constraints. Python local 3.13; Linux/Python 3.13 trong CI. Không claim Python 3.12 hoặc external resource live đã được xác minh.

Native tests thêm controlled SKIP LOCKED claim, quota reservation/window race, no open transaction lúc fake generation, withdrawal trước/sau finalize, stale lease và real-time crash recovery. Không coi PGlite là native concurrency. Local giữ -p no:cacheprovider vì ACL cache cũ; không bỏ test hoặc làm yếu Phase 4–7 assertions.

### Failures đã xử lý

Native CI đầu phát hiện deferred question readiness trigger chạy sau khi narrow definer sink trả về, gây thiếu bank SELECT. Đã flush existing constraint trong sink rồi restore DEFERRED, giữ constraint bật và không cấp broad bank read. Shared native fixtures còn giữ source ACTIVE từ case trước khiến retrieval hợp lệ chọn nguồn khác citation fake; đã scope fixture refs và retire source test sau mỗi case, giữ history/assertions. Một push chỉ fail Ruff indentation sau literal wrapping; full format/check scope đã sửa. Không giấu các run thất bại hoặc sửa assertion để đạt PASS.

## Evaluation: FAKE_PROVIDER / SYNTHETIC

Actual pgvector SQL/source/job/graph/finalizer được chạy trên isolated PGlite. Embeddings là lexical orthogonal 3D fixture, generation/usage/errors được lập trình trước. Sáu labelled queries + một no-match; bảy generation cases. Không OpenAI semantic evaluation hoặc expert approval.

| Metric | Kết quả | Mẫu số / ý nghĩa |
| --- | ---: | --- |
| Retrieval Recall@3 | 1.000 | 6 labelled synthetic queries |
| MRR | 1.000 | 6 queries, orthogonal constructed vectors |
| No-source handling | 1/1 đúng | unmatched synthetic query |
| Structured schema valid | 3/4 = 75% | 4 cases có mock output, gồm malformed schema |
| Source references valid | 3/4 = 75% | 4 cases có mock output |
| Generation vượt business validation | 1/4 = 25% | valid / malformed / invalid key / unknown source |
| Successful jobs | 1/7 = 14.29% | tất cả scenarios |
| Fallback | 5/7 = 71.43% | malformed/key/source/timeout/quota scenarios |
| Failed | 1/7 = 14.29% | no relevant source, không fake output |

Các tỷ lệ là behavior coverage của deliberately constructed fixtures, **không** ước lượng chất lượng AI/RAG thật. Structured-valid vẫn có thể key hoặc citation sai; source identity hợp lệ không chứng minh semantic entailment. Fake token counts không phải usage/cost OpenAI thật. Rubric correctness/relevance/clarity/distractor/grounding/level/family đã chuẩn bị, **PREPARED_NOT_SCORED**.

Run review-a **2.19s**, review-b **2.24s**; timing phụ thuộc môi trường, tách deterministic output. Chưa latency/billing benchmark external provider hoặc corpus lớn.

### Reproducibility / provenance

Two seven-case runs review-a/review-b byte-identical; SHA-256 deterministic-results.json:

`77c581ba180fe99b7f93c9d743305da8da21b10279cbc08be8b9d5ef7fee7a50`

Đã kiểm hash file thực và source/migration/dependency manifest. Giữ bốn run sáu-case trước đó với SHA `41fbcc382404a36a53b355deed77f962c57c764c96f7911c9fec241c78f1cca2`; hash mới do bổ sung malformed-schema case, không đổi sáu case cũ hoặc retrieval outputs. Không ghi đè bằng chứng Phase 4/6/7.

Raw evidence ở ignored `output/research/phase8-ai-rag-v1/`: evaluation JSON/manifest/timing, dependency/reference/source/privacy audit, actual local/CI logs và verified ZIP khi bàn giao. Không raw private sources, real bank, raw AI context hoặc participant data được commit hay gắn vào package. Source snapshots chỉ mã nguồn/synthetic fixtures an toàn.

**Live OpenAI generation/embedding: NOT_RUN. Live Cloudflare R2: NOT_RUN.** Không có approved budget hoặc resource permission cho smoke thật trong nhiệm vụ. SDK mock transport, FakeProvider, MemoryStorage và pgvector fixtures không được gọi là end-to-end external PASS.

## Migration / permissions / rollback

Local/CI migration duy nhất **20261210114932_ai_agent_rag_runtime.sql**: NOLOGIN entrypoints, minimal source/config grants, bound media/source withdrawal/lease/window quota guards, narrow assessment/duplicate predicates và candidate sink, source-media/quota indexes. Không new table/column/enum. Definer functions fixed SQL/search_path empty, caller ownership/role rechecked, PUBLIC/anon/authenticated/service_role EXECUTE revoked. Không broad question-key read, content approval write hoặc ability update cho tn_agents.

Giữ Learning ownership bằng internal plan contract; narrow candidate transition chỉ từ owned terminal GENERATE run. Rollback cần stop/drain worker, giữ immutable records, revoke new capabilities/drop new guards bằng reverse migration sau compatibility review; không xóa dữ liệu hoặc tự hạ snapshot thành legacy. Chi tiết ở [job lifecycle](ai-job-lifecycle.md). Chưa apply trên Cloud.

## Files và tài liệu

Thêm modules `agents/{contracts,graph,provider,router,service,validation}.py`, `rag/{pipeline,router,service,storage}.py`, `learning/context.py`, SDK constraints, worker CLI, local migration, synthetic integration/unit/security/evaluation tests và research evaluator. Sửa main/router/core settings/database capability allowlist, CI, environment example và DB invariant tests. Danh sách đầy đủ `git diff --name-status bbdc7c3..HEAD` và root manifest.

- [Graph/context/provider/runtime](ai-agent.md)
- [Source ingestion/storage/retrieval/withdrawal](rag-pipeline.md)
- [Queue/lease/quota/migration rollback/errors](ai-job-lifecycle.md)
- [Validation/injection boundary/expert rubric/evaluation](ai-validation.md)
- [Implementation status](implementation-status.md), [research README](../research/README.md), [backend setup](../backend/README.md)

## Giới hạn / blocker / quyết định cần review

- Không production AI policy/model/budget/relevance threshold/embedding registry/source approval được cài. CX-06 chất lượng/chi phí/chunking/relevance vẫn cần thẩm định; không chọn defaults từ fixtures.
- Live OpenAI/R2, real expert scoring và participant study chưa chạy. Cần operator budget, source rights và credentials ngoài Git để thực hiện smoke thật sau review.
- Semantic correctness/near-duplicate family/hallucination không được giải quyết bằng hash hoặc AI self-review. Candidate ở DRAFT đến khi đủ review; chưa tự issue practice/answer screen.
- Expert source ingestion bounded theo size/chunks/call và có usage metadata nhưng chưa có rolling-window billing ledger riêng. AI job quota là conservative operator units, không exact currency/billing; crash có unknown usage. Đây là điều kiện vận hành live cần giải quyết.
- Worker CLI xử lý một owner/job; chưa global scheduler/daemon hoặc source ingestion worker queue. Source HTTP processing bounded và explicit activation, không ngầm khởi chạy dịch vụ.
- Current source ingestion tạo source_key mới/version 1; replacement/version-authoring UI/API và PDF parser chưa mở rộng. Exact cosine scan chưa benchmark/index theo dimension/model trên corpus production lớn.
- Internal plan DRAFT contract chưa learner confirmation/progress UI/revision/reassessment end-to-end. Existing progress chỉ đọc nếu hợp lệ. Chưa Mobile Assessment/Learning UI đầy đủ, Pilot, IRT calibration hoặc expert model validation thật.

Không blocker thuật toán Phase 4–7 bị thay đổi; các điều kiện live/production/scientific validation trên vẫn mở. Dừng tại PR #6 cho ChatGPT review; không merge hoặc Phase 9.
