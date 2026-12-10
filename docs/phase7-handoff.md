# Phase 7 handoff — GACAT & Adaptive Assessment

Ngày 10/12/2026. Branch `feat/gacat`, PR [#5](https://github.com/hung981vpp/iterprep/pull/5), base main (draft review, Supabase Preview SKIPPED). Chỉ bàn giao để review, không tự merge hoặc chuyển Phase 8.

## Git và kiến trúc

PR #4 đã được kiểm exact HEAD `036a490f96df2c0021b2a3931a1b56712657a973`, CI, mergeability và workflow; merge commit **7e908f9551094c3ac271fee1d1f0c0640912a369**. Local main đồng bộ rồi tạo feat/gacat. Không force push/rewrite/xóa branch.

- `1138fc8ccbc7e1b7cd721eed66c719ebe27e529b`: frozen selectors, hard coverage, transaction integration và regressions.
- `0830b13fbb2ff2d93f84a608e38d6c783b7c5475`: reproducible synthetic study, artifact tests, CI smoke.

Không migration, grant, bảng hoặc dependency mới. Dùng settings/scope_snapshot/selection_trace hiện có; không thay DB/Cloud/VPS. Rasch/EAP và Bayesian engine giữ nguyên bytes; legacy RoundRobin và hard-eligibility AST không đổi. Công thức, policy, pseudocode/flow, complexity và giới hạn ở [gacat-algorithm.md](gacat-algorithm.md).

## Kiểm thử thực tế

- Baseline Phase 6: 474 backend PASS, gồm 32 native PostgreSQL; database/RLS 47 PASS.
- Full backend local trước ca đa framework bổ sung: **492 PASS / 0 FAIL / 45 native SKIP**, 242.37s.
- Chạy lại toàn bộ test mới local, gồm đa framework: **51 PASS / 0 FAIL**, 31.77s.
- Database invariants/RLS local: **47 PASS / 0 FAIL**. Ruff check/format sạch, 95 files.
- Native local chưa cấu hình; không suy concurrency từ PGlite. CI dùng PostgreSQL 17 nhiều connection thật và restricted tn_assessment/tn_content, không nới UPDATE quyền.
- [CI source 0830b13](https://github.com/hung981vpp/iterprep/actions/runs/48531892874): **538 backend PASS / 0 FAIL / 0 SKIP**, 316.86s, gồm **45 native PostgreSQL PASS**. Database/RLS 47 PASS; Ruff check/format, cả ba simulation smoke, Mobile/Admin format/codegen/analyze/test đều PASS. Push và PR workflows đều success.
- Tổng test tăng 474 → 538 (+64); native tăng 32 → 45 (+13). CI final documentation HEAD được kiểm lại trước khi bàn giao; link hiện hành ở PR #5.

Có một warning Starlette/httpx cũ. Full run đầu dừng ở test collection do helper thiếu repo-root import; đã sửa test adapter và rerun PASS. Ca đa framework mới từng có lỗi syntax trong fixture, đã sửa và rerun; không làm yếu assertion đã nghiệm thu.

Test mới kiểm independent score goldens, domain/invalid weights/zero terms, ties/order/seed, no mutation, stale content/model/context, missing diagnosis, same family, hard coverage và exhaustion, frozen config/legacy restore, exclusions, exact multi-framework model activation, replay/no leak, start/answer rollback. Native thêm controlled withdrawal trước/sau publication, issuance trước withdrawal, waiting rollback/replay và consistent GET; test cũ Phase 4–6 giữ nguyên.

### Golden

| Component | Reference độc lập | Actual | Error | Tolerance |
| --- | ---: | ---: | ---: | ---: |
| I, b=-2.5 / truncated Normal prior | 0.3411837353985647 | 0.3411837359429607 | 5.44e-10 | 2e-07 |
| G, Fraction predictive/Bayes + Shannon | 0.003035541003696768 | 0.003035541003696851 | 8.33e-17 | 1e-12 |
| Weighted qA / qB (System Design) | .658 / .580 | .658 / .580 | <=1.11e-16 | 1e-15 |

### Kiểm chứng bổ sung toàn bộ output

Offline verifier trong gói bằng chứng không gọi update/estimate của hai engine:
Fraction Bayes kiểm **34.560 steps**, quadrature scalar kiểm **5.760 measured final
skill estimates** (469 response sets duy nhất sau cache), math.fsum kiểm lại metrics.
Sai số lớn nhất: probability **3.33e-16**, entropy **1.21e-15**, EAP grid so với tích
phân liên tục **7.24e-7**, SD **1.31e-6**, metrics **1.11e-16**. Dung sai Bayes/entropy/
metrics 1e-12, grid so với continuous mean/SD 1e-4; không sửa assertion engine/test.
Shortage theta/SD vẫn null. Đây là kiểm chứng số học SYNTHETIC, không thẩm định model.

## Thiết kế nghiên cứu

**SYNTHETIC/SIMULATION**, không người học thật, calibration hoặc chứng cứ GACAT vượt trội thực tế. Ba seeds 247/248/249, 24 virtual learners/seed = **72 unique simulated learners**, hai skill, 24 virtual items/families. 11 scenarios × 4 strategies × 72 learners = **3.168 sessions**, **6.336 skill estimates**, **34.560 response steps** trong mỗi run. Các session lặp cùng virtual learner không phải các đối tượng độc lập.

Cùng bank/model/true theta/hypothesis/potential outcomes/eligibility/coverage/budget/stop trong mỗi scenario. Một option A/B/C vừa quyết định correctness vừa là Bayesian observation; outcome không phụ thuộc strategy. GACAT weights khai báo trước, không tuning/seed selection.

**DGP không exact matched:** correctness sinh Rasch(theta-b), distractor theo latent hypothesis; diagnosis likelihood có P(correct|H)=.5 cố định. E thêm prior hoặc likelihood sai đặc tả. Không thể dùng kết quả này để khẳng định độ chính xác misconception ngoài thực tế.

### A fixed budget và B common adaptive stop

| Method | RMSE | MAE | Bias | Mean SD | Mean items | Coverage |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| RANDOM_V1 | 0.7090 | 0.5623 | 0.0626 | 0.7295 | 12.00 | 100% |
| RULE_BASED_V1 | 0.6167 | 0.5111 | -0.0057 | 0.6732 | 12.00 | 100% |
| IRT_CAT_V1 | 0.6286 | 0.5186 | 0.0052 | 0.6735 | 12.00 | 100% |
| GACAT_V1 | 0.6429 | 0.5174 | -0.0070 | 0.6826 | 12.00 | 100% |

| Method | Precision decided | Recall decided | F1 decided | Brier all | Abstention | Full-population detection |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| RANDOM_V1 | 0.9630 | 0.8667 | 0.9123 | 0.0675 | 22.92% | 57.78% |
| RULE_BASED_V1 | 0.9500 | 0.9048 | 0.9268 | 0.0863 | 29.86% | 42.22% |
| IRT_CAT_V1 | 0.9545 | 0.9545 | 0.9545 | 0.0788 | 28.47% | 46.67% |
| GACAT_V1 | 0.9667 | 0.9355 | 0.9508 | 0.0543 | 19.44% | 64.44% |

GACAT RMSE **.6429** hơi kém IRT-CAT **.6286** và rule-based **.6167**; Brier **.0543** tốt hơn IRT-CAT **.0788**, abstention thấp hơn nhưng F1 trên decided hơi thấp hơn. Đây là trade-off của fixture, không kết luận GACAT tốt nhất.

Với SD threshold SYNTHETIC **.55**, cả A và B đều đi hết **12 items**, stop MAX_ITEMS, insufficient evidence 100%; B không có early stop, nên số học A/B giống nhau. Không hậu kiểm đổi threshold để tạo kết quả có lợi. Coverage/role-weighted coverage đều 100%, boundary warnings 0% ở A/B; không có bằng chứng hiệu quả dừng sớm hoặc precision .55 trong ngân sách này.

### Theo seed và skill (A, RMSE)

| Seed | Method | All | s0 | s1 |
| --- | --- | ---: | ---: | ---: |
| 247 | RANDOM_V1 | 0.7478 | 0.8550 | 0.6224 |
| 247 | RULE_BASED_V1 | 0.6445 | 0.6893 | 0.5962 |
| 247 | IRT_CAT_V1 | 0.6522 | 0.7068 | 0.5927 |
| 247 | GACAT_V1 | 0.6118 | 0.6344 | 0.5883 |
| 248 | RANDOM_V1 | 0.6835 | 0.6780 | 0.6889 |
| 248 | RULE_BASED_V1 | 0.6145 | 0.6102 | 0.6186 |
| 248 | IRT_CAT_V1 | 0.6359 | 0.6295 | 0.6423 |
| 248 | GACAT_V1 | 0.6887 | 0.5334 | 0.8149 |
| 249 | RANDOM_V1 | 0.6940 | 0.8090 | 0.5557 |
| 249 | RULE_BASED_V1 | 0.5899 | 0.6737 | 0.4920 |
| 249 | IRT_CAT_V1 | 0.5963 | 0.6830 | 0.4947 |
| 249 | GACAT_V1 | 0.6256 | 0.6540 | 0.5958 |

### Sensitivity, ablation và misspecification (GACAT, pooled ba seed)

| Scenario | RMSE | Brier | F1 decided | Abstention | Coverage |
| --- | ---: | ---: | ---: | ---: | ---: |
| C_weights_ability | 0.6236 | 0.0728 | 0.9545 | 27.08% | 100% |
| C_weights_diagnosis | 0.6526 | 0.0357 | 0.9620 | 7.64% | 100% |
| D_information_only | 0.6286 | 0.0788 | 0.9545 | 28.47% | 100% |
| D_no_coverage_bonus | 0.6236 | 0.0581 | 0.9474 | 22.22% | 100% |
| D_no_diagnosis | 0.6392 | 0.0842 | 0.9091 | 28.47% | 100% |
| D_no_role | 0.6207 | 0.0615 | 0.9630 | 22.92% | 100% |
| E_likelihood_misspecified | 0.6483 | 0.6854 | 0.0000 | 28.47% | 100% |
| E_missing_coverage | UNMEASURED | 0.2150 | null | 100.00% | 0% |
| E_prior_misspecified | 0.6428 | 0.1526 | 0.8431 | 28.47% | 100% |

Full JSON/CSV giữ mọi method/seed/scenario/skill, không chỉ các hàng GACAT. Ablation C vẫn giữ hard coverage. I-only GACAT có cùng ranking với IRT-CAT. Khi likelihood đảo, F1 quyết định về 0 trên fixture này; không che lỗi model bằng missing-model fallback. Shortage: mọi phương pháp dừng COVERAGE_LIMIT trước issuance, 0 answers, coverage 0%, abstention 100%, theta/SD null; Brier .2150 chỉ phản ánh prior không evidence.

### Timing (environment-dependent)

| Method | Mean selection ms (A) | P95 ms (A) |
| --- | ---: | ---: |
| RANDOM_V1 | 5.259 | 6.651 |
| RULE_BASED_V1 | 5.084 | 6.211 |
| IRT_CAT_V1 | 4.926 | 5.936 |
| GACAT_V1 | 5.124 | 6.353 |

Run A: **258.95s**; run B: **225.84s**. Bao gồm validation, fingerprint, trace và tính components; không phải latency API/DB/network hoặc benchmark ngân hàng production lớn. Timing không deterministic và không được đưa vào phép đối chiếu bytes.

## Reproducibility và artifact

Hai run đầy đủ ở `output/research/phase7-gacat-study-v1/run-a` và `run-b`, không overwrite. Run B gắn source commit `0830b13fbb2ff2d93f84a608e38d6c783b7c5475`; source snapshots và hashes được giữ riêng. Worktree dirty chỉ vì docs đang hoàn thiện và .vscode của người dùng; mọi source trong manifest khớp commit sau chuẩn hóa LF. Run A được giữ làm lịch sử trước commit, không sửa manifest cũ.

| Deterministic file | SHA-256, giống nhau từng byte A/B |
| --- | --- |
| deterministic-results.json | ff9f449ee413d5832e0afafc7e829719fb45c6e2e50823b0e1a2e9441cade16d |
| estimates.csv | bcaaf62b57ed630525ce81076e1a6a2978326f293077770d57764161852152c2 |
| metrics.csv | c00c46901e95b5c6d04cb355b1f329c6abb5758e776d614df46dc51a2bcd4fcd |

Đã kiểm hash file thực của tám artifact trong hai manifest, source hashes của run B, toàn bộ 34.560 response steps (common option, correctness và không lặp câu), byte equality của ba deterministic files. Unit test cũng kiểm UTF-8/LF, hashes và chống overwrite. Manifest có seeds/config/policy/stop/bank/model/source hashes, dependency/engine versions; timing ở file riêng.

Giữ nguyên evidence Phase 4/6, gồm accepted Phase 6 ZIP SHA-256 `c419f0c6f8cea30002ef85d3f9fe51de28eec7ef8185c3e488ed962c782d941c`. Muse source SHA-256 vẫn `54e9cad586c7851e41856b125cf0760e12288aeac6adaf5d538bffac36226f81`. Không sửa hoặc đưa bank/ZIP này lên Git.

## Files

Thêm: `backend/app/assessment/adaptive.py`; `backend/tests/integration/adaptive_fixture.py`, `test_adaptive_assessment.py`; `backend/tests/unit/test_adaptive_selection.py`, `test_gacat_simulation.py`; `research/simulation/gacat_synthetic.py`, `gacat_simulation.py`; `docs/gacat-algorithm.md`, `phase7-handoff.md`.

Sửa: `backend/app/assessment/configuration.py`, `repository.py`, `selection.py`, `service.py`; `backend/tests/integration/test_assessment_native.py`; `.github/workflows/checks.yml`; `docs/assessment-service.md`, `assessment-api.md`, `implementation-status.md`; `research/README.md`.

## Giới hạn và quyết định cần review

- Chưa có production weights, likelihood, stop/coverage/exposure policy hoặc config nghiệm thu thực nghiệm. Không tự phê duyệt model hoặc dữ liệu thật.
- Bank Muse vẫn RESEARCH/UNREVIEWED/IRT null, không được đánh giá chính thức; Cloud chưa có framework/config/bank đủ điều kiện để chạy nghiệp vụ production.
- 72 virtual learners, hai skill, bank nhỏ và DGP misspecified chỉ dùng kiểm phương pháp; chưa confidence interval, tuning/evaluation split vì không tuning, study thật hoặc large-bank performance.
- Chưa early stop ở threshold .55; không kết luận tăng hiệu quả hoặc giảm số câu. Cần study thiết kế trước với precision/budget phù hợp sau review.
- New coverage targets tiếp tục yêu cầu mọi snapshot skill ít nhất stop.min_per_skill; không thay semantics optional-skill publication trong Phase 5. Config đa framework cần khai báo coverage exact ID/version cho từng scope.
- Chưa UI chọn/biên soạn policy, Agent/RAG/Learning Plan, full mobile assessment, reassess, Pilot API hoặc calibration thật. Không Cloud/VPS/migration deploy.

Không blocker triển khai local còn biết sau khi CI được xác minh; điều kiện vận hành/nghiên cứu thật nêu trên vẫn mở. Dừng tại PR #5 để ChatGPT review.
