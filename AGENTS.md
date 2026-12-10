# IterPrep project decisions

Read `docs/architecture.md` when adding features or changing module boundaries.
`docs/implementation-status.md` describes what is implemented versus still preview.

- Keep `mobile/`, `admin_web/` and `backend/` as separate applications in this repo.
- Flutter uses Riverpod, GoRouter, Dio and Cupertino UI with Warm Editorial styling.
  Use Be Vietnam Pro exclusively for interface typography, including headings.
  Organize by feature with domain/data/presentation where implemented. Generic skill
  examples using ChangeNotifier, Provider/get_it, Material or a global type-first tree
  are examples to adapt; they do not replace these selected project conventions.
- `career` is the working feature template. Keep UI/controllers free of direct HTTP,
  JSON persistence and platform-storage calls. Compose adapters in feature providers.
- Preserve existing cache keys and serialized data when refactoring. Generated Dart
  files live next to their source annotations and are regenerated with build_runner.
- On this Windows machine, use the portable launchers under `E:\DATN\xcross` or load
  `portable-env.ps1` before SDK commands. See the README iOS section and the installed
  `xcross-flutter-ios` skill for native builds. Web success is not iOS verification.
- While iterating on iPhone or BlueStacks, keep the Flutter/xcross debug session open and
  prefer hot reload (`r`) or hot restart (`R`). Do not rebuild/reinstall for routine
  UI edits. Rebuild only when the change cannot be applied in the current debug session.
- For iOS debug, use `scripts/debug-ios.ps1`. Preserve the debug-only Dart plugin
  registration in `app/ios_debug_plugins.dart` until xcross hot restart has been
  verified to register federated plugins itself; see `docs/ios-debug.md`.
- Backend remains a modular FastAPI service. The selected deployment is Docker
  Compose/Caddy with Supabase Cloud; a skill's managed-cloud example does not change it.
- Assessment owns scoring/results; AI/Learning cannot update ability results. Keep
  preview, practice and real assessment data distinct. Supabase Cloud provides Auth
  and PostgreSQL/pgvector; Cloudflare R2 stores media/documents. Database rows retain
  metadata/object keys. FastAPI checks file access and issues temporary upload/download
  URLs. R2 credentials and other backend secrets stay server-side.
