# Trac Nghiem 247 app logo

## Version 1

- Asset: `app-logo-v1.png`.
- Created with the built-in `imagegen` tool on 2026-12-08.
- Concept: code brackets, an open book and a checkmark, using terracotta and ivory to match Warm Editorial.
- Source: `C:\Users\ADMIN\.codex\generated_images\01a25399-4525-78a2-9c36-ad5819064462\exec-b78ba901-709f-4686-9512-1472eb0a1940.png`.
- This raster design is the source for the Android and iOS launcher icons.
- `mobile/flutter_launcher_icons.yaml` configures legacy/adaptive Android icons and opaque iOS icons. Regenerate from `mobile/` with `E:\DATN\xcross\flutter.cmd pub run flutter_launcher_icons`.
- Native icon changes require rebuilding and reinstalling the app; ordinary UI edits still use the existing debug session and hot reload.
- Generator documentation: https://pub.dev/packages/flutter_launcher_icons
- After regeneration, review `ios/Runner.xcodeproj/project.pbxproj`: `ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS` must stay `YES` (the generator can accidentally set it to `AppIcon`).
- Installed on the connected iPhone on 2026-12-08; the icon read back through SpringBoard matches this design. Local ignored verification image: `tmp/iphone-installed-app-icon.png` at the repository root. Android resources are generated; installation on BlueStacks was skipped at the user's request.

## Generation prompt

```text
Use case: logo-brand
Asset type: original primary mobile app icon for the Vietnamese IT quiz and adaptive learning application Trac Nghiem 247.
Primary request: Design ONE polished, distinctive icon, not a presentation board. Create a beautifully balanced geometric emblem combining a pair of coding angle brackets with a single confident quiz checkmark. The checkmark is the focal point; the surrounding bracket geometry subtly evokes an open book and forward learning. Reduce this idea to a coherent bold silhouette, with a few generous smooth geometric strokes and carefully tuned negative space, not three separate clipart symbols. The right bracket can visually participate in the upward check stroke.
Style: refined contemporary flat vector-like brand mark; approachable, intelligent, quiet confidence, Warm Editorial identity.
Palette: flat rich warm terracotta background #8C492D; emblem warm ivory #FFF4DF. Only these two colors; high contrast.
Composition: single centered ivory emblem occupying about 60 percent of a full square canvas, generous optical padding, symmetric overall weight with an energetic asymmetric check. Full-bleed solid terracotta background reaching all four edges. Crisp professionally drawn contours, substantial strokes and clean negative space readable at 32 pixels.
Constraints: no letters, no words, no numbers, no captions, no gradients, no shadows, no texture, no mockup, no device, no extra star, no badge, no small decorative details, no border. Do not draw rounded exterior corners; the operating system supplies the app icon mask. Deliver only the square app icon image.
```
