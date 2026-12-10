# Phase 6 final review — content identity và framework activation

Baseline được nghiệm thu: PR #4 tại 64c2e2e71958d2945ef58993f385bc741d477a04.
Nhánh feat/knowledge-diagnosis, [PR #4](https://github.com/hung981vpp/iterprep/pull/4)
được cập nhật để review, không merge. Source fix 564de77173e99d2c608d52ce5190d873f7d80da3;
fixture-only correction 534f62c73ffcf0e5ab2de9931bce1dc7a6c9fd26. Không rewrite history.

## Hai vấn đề được giải quyết

| Review item | Binding/behavior | Regression proof |
| --- | --- | --- |
| P1 content identity | Validated mapping khai báo attested content_hash, hash thuộc model fingerprint và activation snapshot; đối chiếu exact DB content ở start/restore | Actual QuestionRepository.create/update/review trên DRAFT và REVISE, sửa stem/options giữ qID/family/option IDs; old hash không match nên chặn |
| P2 framework scope | Bundle applications gắn model với exact framework/version và scale_link_version/evidence_ref; validate full global bundle trước projection | Một latest config chứa private-A, private-B, shared model dùng hai framework, framework C không model vẫn Rasch/EAP |
| Không silent filtering | Schema/likelihood/content/applicability/membership/provenance của mọi model đều được kiểm | Corrupt model chỉ áp dụng framework B vẫn bị reject ở framework C/no-model, không fallback config cũ |
| Restore/pinning | Config ID/version, source fingerprint, active IDs/fingerprints/projected bundle và learner-goal framework FK | Pin tampering/rehashed snapshot hoặc đổi root framework sang một framework khác hợp lệ cũng bị chặn |

Thuật toán đã nghiệm thu không viết lại: AST mọi hàm module-level engine.py giống
accepted HEAD; chỉ QuestionMapping metadata/validator và DiagnosisModel schema version đổi.
Rasch/EAP và selection.py byte-unchanged. Likelihood/prior/threshold không thay.

## P1 chi tiết và compatibility

Model metadata v2 bắt buộc field content_hash, VALIDATED không null; CANDIDATE có thể
null và không update posterior/IG. Runtime không lấy DB hash để thêm vào model cũ,
không tự nâng schema, không giả định likelihood đã được review lại. Model/bundle v1
không thể kích hoạt như schema v2: cần attestation/phiên bản mới thực sự trong quy trình
được phép riêng. Không sửa record/snapshot/config cũ hoặc ngân hàng Muse.

Question authoring hash được tính lại khi body đổi, kể cả IDs giữ nguyên; revision còn
thay đổi theo workflow review, nên content hash là binding nội dung thay vì chỉ dựa revision.
Hard eligibility và withdrawal fence giữ nguyên. Retire không đổi content hash, không
đổi model/likelihood hoặc reset posterior; scoring/publication theo live eligibility Phase 5.
Phase 5 snapshot/config không diagnosis key giữ nguyên hành vi đã nghiệm thu.

Không thêm schema DB, migration, grant hoặc dependency. Chỉ thêm SELECT content_hash,
framework membership và immutable goal-framework FK trong capability tn_assessment có sẵn.
Không API mới hoặc learner payload chứa hash/likelihood/internal posterior.

## P2 scope và lineage

applications[] phải có model_id, framework_id, framework_version, scale_link_version,
evidence_ref. Link khớp framework_scale_links trong immutable config. Shared model dùng
chung skill cần application attestation cho từng framework; một framework/version/skill/
scope chỉ một model, không ambiguity. Model khác nhau được phép cùng skill/scope nếu
framework khác nhau và không giao nhau applicability. Không wildcard/global default.

Mọi model phải có application hợp lệ, không orphan hoặc unknown reference; các validated
content mappings đều đối chiếu catalog trước khi lấy active subset. Mapping ứng viên có
status chưa validated là explicit skip, không bị đánh đồng với hỏng schema/model đã kích hoạt.

Pin chứa config ID/version, framework/version, source_bundle_fingerprint, active_model_ids,
active fingerprints và projected bundle/applications. Full global bundle vẫn ở frozen
measurement_settings. Restore tính lại pin, full catalog và exact goal FK; không silently
hot-swap model hoặc nâng cấu hình đang diễn ra. Latest PUBLISHED config toàn hệ thống giữ
nguyên, không chọn config cũ theo framework hay khi config mới invalid.

Không applicable model: active IDs/states rỗng, Rasch/EAP bình thường, audit reason cũ
NO_MODEL_FOR_SKILL với pin rõ phạm vi. Legacy no diagnosis key là NOT_CONFIGURED. Có
model áp dụng nhưng thiếu question component là MISSING_MAPPING/MISSING_LIKELIHOOD;
model malformed hoặc binding mismatch là error, không reason không áp dụng.

## File thay đổi

- backend/app/diagnosis/engine.py: chỉ schema v2 + content identity metadata/validation.
- backend/app/diagnosis/runtime.py: applications, full-before-projection validation và activation pin.
- backend/app/assessment/repository.py: content_hash/framework/goal SELECTs dưới existing RLS.
- backend/app/assessment/service.py: scope catalog validation ở start/restore và immutable goal check.
- research/simulation/diagnosis_synthetic.py: declared virtual synthetic content identities/schema v2.
- backend/tests/integration/diagnosis_fixture.py: explicit synthetic hashes/framework attestations cho model mới.
- backend/tests/integration/test_diagnosis_assessment.py: giữ assertions, expected pin có scope binding.
- backend/tests/integration/test_diagnosis_content_scope.py (mới): content/framework regression cases.
- backend/tests/integration/test_assessment_native.py: thêm ba native cases, không bỏ assertions cũ.
- docs/bayesian-knowledge-diagnosis.md, assessment-service.md, assessment-api.md,
  implementation-status.md, phase6-handoff.md, research/README.md và tài liệu này.

## Kiểm thử thực tế

Accepted baseline: 446 backend PASS, trong đó 29 native; database 47 PASS. Hai nhóm
numerical/golden/simulation + old diagnosis integration đã rerun **73 PASS** sau schema
change. Nhóm regression content/scope đầu tiên **22 PASS**, sau đó thêm ba scope cases.
Database/RLS full **47 PASS**, Ruff check/format sạch (88 files).

Full local lần đầu: 441 PASS / 1 FAIL / 32 native SKIP. Test mới đổi root framework nhưng
chưa đổi scale pin nên bị Phase 5 measurement_state_invalid chặn trước diagnosis guard.
Sửa fixture để scale pin nhất quán và đi tới đúng immutable-goal check, giữ nguyên assertion
`diagnosis_state_invalid`; test targeted PASS. Native source CI đầu: 473 PASS / 1 FAIL
chính fixture đó, không có native fail. Không suppress, bỏ test hoặc yếu assertion.
Sau correction, full rerun local **442 PASS / 0 FAIL / 32 native SKIP**, 251.58s.
[Corrected source CI 534f62c](https://github.com/hung981vpp/iterprep/actions/runs/48518228697):
**474 backend PASS / 0 FAIL / 0 SKIP**, 231.80s, gồm **32 native PostgreSQL PASS**.
Database **47 PASS**, cả hai Flutter jobs PASS, GitGuardian PASS; Supabase Preview SKIPPED,
không deployment. Một warning Starlette/httpx cũ. HEAD documentation cuối xem PR checks,
source giữ nguyên; không tuyên bố test chưa chạy.

Native PostgreSQL vẫn dùng production transaction code/dedicated roles trên disposable CI;
thêm same-ID content edit qua Content capability và multi-framework activation cases.
Toàn bộ accepted idempotency/concurrency/withdrawal/publication/RLS/GET regressions giữ lại.
Local không có native server; PGlite không được báo là concurrency proof.

## Simulation/golden và bảo toàn lịch sử

Giữ nguyên accepted ZIP SHA-256
58336d152e72b8671bc799964bde8a2ecb786054a21601afa7ffacd602b87cc2;
34 file lịch sử được đối chiếu hash không thay đổi. Không ghi đè Phase 6 simulation,
golden, manifest, raw output hoặc ZIP trước.

Hai run mới: seed 247, 300 synthetic learners, 8 independent families/items, 3 sensitivity
scenarios, output/research/phase6-final-review/run-a và run-b. Mỗi manifest giữ config,
engine/library/source hash và source commit 564de77. Correction 534f62c chỉ là test fixture,
không đổi source engine/factory/simulation. New deterministic files byte-identical;
SHA-256 mới 1138263ae786ff2e091088a6931eb5f069f0999b92341fafff6967e2bcf32b39.

Old SHA 5be782a929661ba0005dab15b1c6056a7812ec06e9c9edd7f9093d5ba3a71966 đổi vì model schema=2
và explicit content_hash nằm trong model/fingerprint. Chỉ hai keys metadata model và
model_fingerprint khác ở mỗi scenario; toàn bộ 7.200 posterior steps, truth/options,
entropy/count/config/metrics giống chính xác, maximum numeric delta=0. Manifest lineage
schema-change-and-reproducibility.json ghi lý do và old/new hashes. Runtimes 2.408581s và
2.130734s tách khỏi deterministic output, không coi là benchmark production.

Rerun Fraction Bayes golden .6/.9/.8 max error 2.220446049250313e-16; independent entropy gain
error 5.551115123125783e-17, tolerance 1e-12. AST proof ở accepted-algorithm-ast-verification.json,
golden proof ở golden-verification.json trong output mới. Mọi dữ liệu SYNTHETIC/SIMULATION,
không participant validation, model approval/calibration thật hoặc bằng chứng GACAT.

## Giới hạn và điểm dừng

Không model/policy production thẩm định, không tự chốt prior/likelihood/threshold,
không Cloud/VPS apply/deploy/import hoặc sửa 72 Muse. Model v1 thiếu binding không được
migrate tự động; runtime v2 yêu cầu attestation thật cho version mới nếu sau này vận hành.
Không model authoring workflow, joint model, GACAT/RAG/Agent/Learning Plan trong lần sửa này.

Content hash là attestation từ authoring service/database trusted; không có quy trình tự
kiểm chứng tính khoa học của likelihood. Cấu hình global malformed bị chặn toàn bộ theo
chủ ý, không fallback/che lỗi bằng scope filter. Chưa benchmark performance tải lớn của
full-bundle catalog revalidation; giữ architecture modular monolith và fences hiện hành.

Public commits chỉ code/docs/fixtures tổng hợp. Bank/keys/private ZIP/credentials/participant
outputs không lên GitHub. .vscode/ user vẫn untracked, giữ nguyên. PR #4 không merge;
dừng bàn giao để ChatGPT review cuối, không sang Phase 7.
