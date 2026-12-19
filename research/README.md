# Nghiên cứu

- `simulation/`: mô phỏng với seed và năng lực chuẩn.
- `experiments/`: cấu hình, đầu vào và manifest cho từng lần chạy.
- `results/`: đầu ra được truy vết theo cấu hình/phiên bản.

Đã có lõi Rasch/EAP và mô phỏng số học SYNTHETIC; chưa có thực nghiệm trên người tham gia. Dùng lõi đánh giá từ backend ở bước
hiện thực sau; không sao chép thuật toán sang client. Không trộn dữ liệu mô phỏng vào
hồ sơ người học thật. Chỉ báo RMSE/MAE hoặc Precision/Recall/F1 khi có đối chứng phù hợp.

## Question Bank Research v0.3

- `mappings/competency-v0.3.json`: ánh xạ 21 kỹ năng nghiên cứu sang taxonomy vận hành,
  giữ hash/version và đánh dấu tương đương một phần; không seed kỹ năng/framework.
- `tools/analyze_jd_v03.py`: thống kê mô tả offline, một JD/kỹ năng chỉ đóng góp tối đa
  một lần; giữ cả kỹ năng không có bằng chứng. Tần suất không phải ngưỡng theta.
- [Bảng ánh xạ](../docs/research-skill-mapping.md), [API/importer](../docs/question-bank-api.md),
  [thiết kế pilot](../docs/pilot-study-design.md), [trạng thái](../docs/implementation-status.md).

Ngân hàng thật, đáp án, báo cáo theo item và đầu vào nghiên cứu nằm ngoài Git trong
`output/research/` hoặc thư mục private do người vận hành cung cấp. Gói v0.3 giữ nguyên
48 câu corrected v0.2.1, thêm 24 câu/24 họ mới; 72 câu vẫn chưa được chuyên gia duyệt.
Không coi QA kỹ thuật, dữ liệu mô phỏng hoặc fixture test là kết quả pilot.

### Ngân hàng ứng viên chính hiện tại: Muse v0.3.2

`question-bank-selection.json` lưu package/hash được người vận hành chọn, không chứa
đáp án. Gói Codex v0.3 ở trên chỉ còn là lịch sử. Muse v0.3.2 có 72 câu, 59 item có
content_version/revision_history và 13 item thiếu; importer không suy diễn phần thiếu.
Xem [kết quả tiếp nhận và PostgreSQL local](../docs/question-bank-muse-v032.md).

## Rasch simulation và sensitivity (Phase 4)

`simulation/rasch_simulation.py` gọi trực tiếp engine backend, cho phép seed, số learner,
kỹ năng, item/kỹ năng, phân phối normal/uniform, grid và prior. Xuất kết quả xác định
riêng với runtime. `simulation/grid_sensitivity.py` so sánh grid với tích phân độc lập
trên cùng miền và miền rộng, gồm stress gần biên. `quadrature_reference.py` chỉ là
reference kiểm chứng, không dùng thay engine trong mô phỏng ước lượng.

Tất cả dữ liệu/parameter/response mô phỏng gắn SYNTHETIC/SIMULATION, không ghi DB/hồ sơ
người học, không đọc bank Muse hoặc ánh xạ EASY/HARD sang b. Raw output đặt ở
`output/research/` ignored. Fixture golden số học an toàn ở backend/tests/fixtures/.
Cách chạy, kết quả thực tế, giới hạn và phiên bản ở [psychometric engine](../docs/psychometric-engine.md).


## Bayesian diagnosis simulation — Phase 6

simulation/diagnosis_simulation.py dùng trực tiếp app.diagnosis.engine; diagnosis_synthetic.py
chỉ là model/likelihood factory SYNTHETIC TEST/SIMULATION ONLY, không production default.
CLI cấu hình seed/learners/items/prevalence/prior/generating & inferred likelihood,
thresholds thử nghiệm/family policy và sensitivity. Xuất manifest, deterministic bytes/hash,
truth/response/posterior/entropy/count mỗi bước, Brier all, precision/recall/F1 trên decided
cases kèm coverage/abstention và full-population positive detection rate. Timing tách riêng.

Hai run seed 247 / 300 learner tổng hợp / 8 họ / ba scenarios đã byte-identical. Priors/
likelihood sai đặc tả làm metric khác nhau; không kết luận accurate trên learner thật hoặc
GACAT. Raw output nằm output/research/phase6-diagnosis ignored; không dùng Muse/DB/participant data.
Cách chạy, số liệu, phương pháp và giới hạn ở [Bayesian diagnosis](../docs/bayesian-knowledge-diagnosis.md).


Phase 6 final review: model metadata schema v2 thêm attested content_hash; công thức Bayes/
entropy/IG không đổi. Hai run mới ở output/research/phase6-final-review/ có hash mới do
metadata/fingerprint, toàn bộ 7.200 bước số học và metrics bằng artifact cũ. Không ghi đè
Phase 6 evidence. schema-change-and-reproducibility.json ghi old/new SHA và lý do;
[chi tiết](../docs/phase6-final-review.md). Không tạo attestation cho dữ liệu thật.


## GACAT comparison — Phase 7

`simulation/gacat_simulation.py` gọi trực tiếp production selectors, Rasch/EAP, Bayesian
engine, boundary diagnostics, shared eligibility và stop predicate. `gacat_synthetic.py`
chỉ tạo fixture SYNTHETIC, không chứa Muse/private bank hoặc tham số production.

```powershell
backend/.venv/Scripts/python.exe research/simulation/gacat_simulation.py --seeds 247,248,249 --learners 24 --per-skill 12 --budget 12 --output output/research/phase7-gacat-study-v1/run-a
```

Chọn directory mới cho mỗi run; không overwrite. `--suite smoke` chạy fixed/adaptive
nhỏ, full gồm 11 scenarios A–E. Có JSON/CSV deterministic bytes/hash và timing riêng;
manifest chứa all config/source/model hashes và versions. Same learner/item outcome
cho mọi strategy; một option dùng cho cả Rasch và Bayes. DGP/likelihood có mismatch
được khai báo, không gọi exact matched model. Metric decided đi cùng abstention và
full-population detection; shortage không báo prior mean thành measured ability.
Không tuning weights hoặc tuyên bố GACAT luôn thắng.
[Công thức/phương pháp](../docs/gacat-algorithm.md), [kết quả và manifest](../docs/phase7-handoff.md).


## AI/RAG evaluation — Phase 8

`evaluation/ai_rag_evaluation.py` dùng production pipeline/pgvector/graph/job finalizer nhưng
vectors là lexical orthogonal fixture 3D và generation/errors/usage là FakeProvider. Không
đo chất lượng OpenAI thật, không real expert score hoặc real learner data. Six labelled
retrieval queries + no-match; seven generation cases phân biệt malformed schema, wrong key,
unknown citation, timeout/quota/no sources. MRR/Recall@k không được quảng cáo là real RAG quality.

```powershell
backend/.venv/Scripts/python.exe research/evaluation/ai_rag_evaluation.py --output output/research/phase8-ai-rag-v1/new-run
```

Directory phải mới, không overwrite history. JSON deterministic UTF-8/LF + SHA từ bytes,
timing riêng, manifest ghi policy/dependency/source/migration hashes. SDK mock HTTP test kiểm
serialization/strict schema nhưng **live OpenAI và R2 NOT_RUN** khi chưa có budget/resource
permission. Expert rubric chỉ PREPARED_NOT_SCORED. Xem [validation/rubric](../docs/ai-validation.md),
[Agent](../docs/ai-agent.md), [RAG](../docs/rag-pipeline.md) và [handoff](../docs/phase8-handoff.md).


Phase 8 final-review reruns use a new ignored folder `output/research/phase8-final-review-v1`.
The `review-a`/`review-b` deterministic outputs remain byte-identical to the accepted seven-case
SHA `77c581ba180fe99b7f93c9d743305da8da21b10279cbc08be8b9d5ef7fee7a50`. Source/migration
manifest hashes change to reflect the focused revocation/duplicate fixes; historical evidence
is not overwritten. See [final review](../docs/phase8-final-review.md) for verification and
remaining production prerequisites. Live OpenAI/R2 remain NOT_RUN.

## Learning backend scenario — Phase 9A

evaluation/learning_backend_scenario.py runs actual services with isolated SYNTHETIC bank/
policy/expert fixtures and fake provider, from INITIAL to confirmed ADJUST child. It checks
no practice ability mutation, provenance, independent families, replay and actual carried
progress. Deterministic semantic JSON excludes random IDs/timing; actual UTF-8/LF hashes and
source/dependency/commit manifest are separate. New directories preserve prior experiments.
This verifies behavior, not learner outcomes/AI quality/real expert validation. Live OpenAI/R2
remain NOT_RUN. See [handoff](../docs/phase9a-handoff.md).

Phase 9A final review reruns only the learning backend scenario in a new ignored evidence
directory. Temporal milestone/recovery/replay fixes change source/migration/commit manifests;
old artifacts are preserved. No full Rasch/Bayes/GACAT study or live provider call is required.
See [final review](../docs/phase9a-final-review.md).

## Corpus phát triển M3 — Backend Python/Fresher

[fixtures/m3-backend-python](fixtures/m3-backend-python/README.md) chứa sáu ghi
chú tự biên soạn có provenance UNREVIEWED/SYNTHETIC, SHA-256 và 12 query có đối
chứng. Pipeline backend tạo tám chunk deterministic. Chưa release cho learner.
[Phạm vi M3](../docs/m3-ai-rag-acceptance.md) ghi lại conditional owner budget,
provider NOT_RUN và evaluation offline hiện có. Các tỷ lệ fake không thể hiện
chất lượng retrieval/generation thật.


### M3 corpus retrieval và citations — offline

`python research/evaluation/m3_corpus_evaluation.py --output tmp/m3-corpus-NEW`
chạy đúng 6 nguồn/8 chunk qua ingestion, activation và SQL pgvector retrieval
của backend, với TF-IDF lexical fixture. Vocabulary không nhìn query labels.
12 query có ground truth; valid/unknown/wrong-skill citation và negative scope
được kiểm tra bằng validator hiện có. Kết quả này không phải Cloudflare retrieval
quality hay AI quality. Script từ chối ghi đè evidence. Vòng học end-to-end dùng
lại `learning_backend_scenario.py`; không cần chạy lại các nghiên cứu IRT/Bayes/GACAT.
