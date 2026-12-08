# Trac Nghiem 247 project decisions

Read `docs/architecture.md` when adding features or changing module boundaries.
`docs/implementation-status.md` describes what is implemented versus still preview.

- Keep `mobile/`, `admin_web/` and `backend/` as separate applications in this repo.
- Flutter uses Riverpod, GoRouter, Dio and Cupertino UI with Warm Editorial styling.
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
- Backend remains a modular FastAPI service. The selected deployment is Docker
  Compose/Caddy with Supabase Cloud; a skill's managed-cloud example does not change it.
- Assessment owns scoring/results; AI/Learning cannot update ability results. Keep
  preview, practice and real assessment data distinct. Media uploads use Supabase
  Storage; database rows retain metadata/object keys. Backend secrets stay server-side.
