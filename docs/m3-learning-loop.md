# M3 — nghiệm thu RAG và vòng học độc lập

Không đổi gateway, adapter, migration, engine hoặc publication guards. Generation
9router giữ `cx/gpt-5.6-luna` và account pool; execution chờ quyền backend upstream
và chi phí/quota. Không cài patch gateway. [Giới hạn đã chấp nhận](m3-ai-rag-acceptance.md).
Không gọi lại Embedding, không sửa Cloud, không dùng M2 INSUFFICIENT như năng lực thật.

## Phạm vi kiểm chứng

| Phần | Môi trường và ý nghĩa |
| --- | --- |
| Corpus | Đúng sáu nguồn / tám chunk từ `research/fixtures/m3-backend-python`, giữ hash và nội dung |
| Retrieval | Backend ingestion/activation và SQL pgvector hiện có; vector TF-IDF lexical offline, không phải BGE-M3 |
| Citations | Validator hiện có kiểm tra chunk ID, skill scope, source checksum/locator; không chứng minh semantic correctness |
| Vòng học | API, LangGraph, worker, repositories/controllers và UI hiện có, provider fake trong database PGlite disposable |
| Measurement | Framework/parameter/review fixtures chỉ thuộc phần mềm test, learner riêng; không phải calibration/approval thật |
| Pixel | Bản debug riêng ở `mobile/test/dev`, banner SYNTHETIC, HTTP loopback; không có switch fake-provider trong production app |

Corpus test có 12 query đối chứng: Recall@3 **1,00**, MRR **0,958333**;
12 citation hợp lệ, 12 nguồn không thuộc retrieval bị chặn, 12 sai skill bị chặn.
Negative query không có nguồn và framework isolation PASS. Vocabulary TF-IDF chỉ
đọc corpus, không đọc expected source labels. Mọi nguồn map vào một skill fixture
để kiểm tra SQL scope, không khẳng định sáu skill đã được review cho vận hành.
Hai lượt thành công có JSON byte-identical, SHA-256
`757e671ff199e3e1d6d5103ec46c218e1740ec19448adf3360c29620f49ee84d`.

Kịch bản backend sẵn có chạy lại PASS:
INITIAL → PLAN DRAFT → xác nhận → STUDY → GENERATE → Expert fixture review/release
→ PRACTICE/feedback → REASSESS độc lập → comparison → milestone → ADJUST DRAFT
→ xác nhận revision. Hai plan version, bản cũ SUPERSEDED, progress carry do server,
receipt replay giữ kết quả, practice không đổi posterior INITIAL. Exposure ghi
ASSESSMENT 4 / PRACTICE 1 / SOLUTION 1. Không suy quan hệ nhân quả từ chênh lệch theta.

## Tái lập local, không phát sinh provider call

Từ root checkout đã cài dependencies backend và Node/PGlite:

```powershell
python research/evaluation/m3_corpus_evaluation.py --output tmp/m3-corpus-NEW
python research/evaluation/learning_backend_scenario.py --output tmp/m3-loop-NEW
python scripts/dev/learning_loop_runtime.py --synthetic-only --output tmp/m3-pixel-NEW
```

Launcher cuối chỉ bind `127.0.0.1:8018`, không đọc `.env` hay environment cấu hình
provider/database. Test bearer chỉ đại diện identity synthetic trong process này.
Directory đã tồn tại bị từ chối để giữ evidence. Khi process dừng, database fixture
kết thúc; restart app trong lúc API còn chạy mới kiểm tra khôi phục journal/server.
Không dùng launcher này cho dữ liệu thật, public server hoặc deployment.

```powershell
adb -s emulator-5554 reverse tcp:8018 tcp:8018
cd mobile
flutter run --debug -d emulator-5554 -t test/dev/learning_loop_app.dart --dart-define-from-file=../tmp/m3-pixel-NEW/mobile.json
```

Entrypoint từ chối release/profile và URL ngoài loopback fixture. SharedPreferences
thật trên Pixel dùng account/goal synthetic riêng; production `lib/main.dart` không
import entrypoint hoặc fixture. Giữ app data M1/M2 khi cập nhật (`install -r`), không
uninstall để xử lý khác debug certificate. Bản APK cũ được giữ local để phục hồi.

Candidate AI chưa review vẫn DRAFT, `practice_ready=false`. Nghiệm thu chỉ chuyển
nó qua submit → review → practice-release bằng existing Expert API với rubric
synthetic rõ nhãn trên DB disposable. Không bypass trigger hoặc tự tạo IRT cho câu AI.
Nguồn trong UI vòng học là fixture hiện có; sáu nguồn corpus được đánh giá riêng.

## Nghiệm thu Pixel thực tế

Pixel AVD `IterPrep_Pixel5_API33` / `emulator-5554`, Android API 33:

1. Đọc current goal và readiness qua HTTP API fixture, gửi PLAN từ màn Learning.
2. Mở DRAFT, hiển thị skill/task/criteria và exact source/chunk/locator.
3. Dialog xác nhận version 1; force-stop rồi mở lại vẫn đúng job và ACTIVE plan.
4. STUDY đánh dấu đã đọc qua server. Sinh candidate AI fixture; DRAFT bị chặn
   practice cho tới Expert review/release bằng existing API.
5. Nhận đúng candidate đã release, chọn option stable ID A, backend chấm đúng,
   trả explanation và source, progress 1 lượt đủ tiêu chí.
6. Mở REASSESS đúng plan/task/baseline, trả lời hai câu độc lập, xem comparison
   theta/SD từ server với cảnh báo không suy ý nghĩa thống kê.
7. Xác nhận milestone bằng exact assessment ID. Gửi ADJUST, restart app vẫn
   khôi phục đúng job; version 1 tiếp tục ACTIVE khi version 2 còn DRAFT.
8. Dialog xác nhận version 2; server chuyển bản cũ SUPERSEDED, bản mới ACTIVE.

Toàn bộ dùng learner synthetic mới, không phải account hoặc kết quả M1/M2.
Không gặp lỗi backend nghiệp vụ cần sửa; thay đổi source chỉ thêm tooling/test
và tài liệu. Pixel launcher Windows cần thư mục DLL tạm; Android debug build dùng
`--android-project-arg=kotlin.incremental=false` vì cache Kotlin khác ổ C/E.
Debug certificate được đối chiếu trước `install -r`, không uninstall/reset app.

## Kiểm thử và giới hạn

- Backend AI/RAG/Learning regression: **66 PASS**.
- Hai regression mới: corpus/citation và fresh-process startup với environment/
  `.env` lỗi: **2 PASS**; thêm kiểm tra unauthorized bearer và receipt replay không chạy job hai lần.
- Mobile toàn bộ trước test entrypoint: **606 PASS**, test entrypoint mới **1 PASS**;
  Flutter analyze PASS; debug Android x64 APK build PASS.
- Native concurrency và full regression theo workflow CI giữ nguyên; không gọi PGlite
  là bằng chứng native concurrency. CI exact HEAD được báo riêng trên PR.
- Evidence mới nằm dưới `tmp/m3-learning-loop`, không ghi đè lịch sử M1/M2/Embedding.
- Generation thật, retrieval BGE-M3 trên corpus và semantic AI quality **NOT_RUN**.
  Muốn chạy thật cần quyền/quota cụ thể, không cần thêm subsystem hoặc sửa gateway.
