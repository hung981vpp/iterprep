# Welcome and onboarding assets

`interview-pair-v1.png` is the transparent two-person IT interview illustration
for the onboarding title. Generated with the built-in imagegen tool, using
`welcome-it.png` as the style reference. Original alpha is preserved. The app
applies low opacity and fades the left/bottom edges behind the title. Its right
edge stays inside the heading so the right-hand person is not clipped sideways;
the source image remains unchanged.

Generation prompt:

> Use case: illustration-story. Create a NEW transparent-background mobile onboarding illustration. Reference image is STYLE ONLY: match its warm editorial hand-painted gouache, soft paper texture, gently shaded friendly semi-realistic cartoon people, warm cream, muted terracotta, sage olive, dusty blue and midnight navy. Subject: exactly TWO young adult IT professionals sitting opposite each other in a friendly technical job interview: candidate on left with navy sweater, interviewer on right in muted sage shirt, both in natural side/three-quarter view facing one another, a small light wood desk between them with open laptop and a tiny potted plant. Visible heads, expressive calm faces, hands gesturing naturally, chairs and seated figures. Compact square vignette silhouette, full subjects comfortably framed, simple big readable shapes at 150 px wide. This asset will be used as a quiet low-opacity watermark in the upper-right behind the title of a cream mobile app screen, so keep the composition airy, low visual density, soft edges, no large dark block. NO room background, no wall, no window, no floor rectangle, no badge, no frame, no UI mockup, no text, no logo, no watermark. Real alpha transparency outside the two people, desk, chairs and small plant; do not paint any opaque background. Keep vivid-enough painted subjects; opacity will be applied by the app.

`welcome-it.png` is the bundled IT welcome/login illustration, edited with the
built-in imagegen tool for this project. The scene includes a developer coding
at a workstation inside a cozy sunlit room, with a window, cream wall, wooden
floor and plants. Only the outer margin beyond the room vignette is transparent.
It is not a user upload.

Final image output:
`C:\Users\ADMIN\.codex\generated_images\01a25399-4525-78a2-9c36-ad5819064462\exec-693594e7-3714-499e-8020-4ba84c2eadc5.png`.
The project copy is self-contained and does not depend on that machine path.

Edit inputs:

1. IT developer illustration (edit target): original generated output `exec-53e6a6df-cc0d-411d-940c-037df6ef0632.png`.
2. Cozy reading-room illustration (background/style reference): `exec-e36ccc18-f9c3-45be-b58d-3527b54fbc3c.png`.
Both originals remain under the same generated-images directory above.

Final edit prompt:

> Edit image 1 (the IT developer illustration). Image 2 is the room-background and atmosphere reference. Preserve the friendly young Vietnamese software developer in navy clothing, laptop, code monitor, warm wood desk and dusty blue chair from image 1, but compose a complete cozy INDOOR ROOM SCENE around the workstation matching image 2. Add a clearly visible warm cream plaster wall behind the person and desk, a tall sunlit window on the left with pale golden daylight, a wooden wall shelf with a small trailing plant, a few terracotta plant pots by the window, and a visible wooden floor/oval woven rug under the chair and desk. The wall and window MUST fill the space behind the developer: the interior background is an essential part of this illustration, with the same cozy room feeling as image 2. The person should be naturally seated working at the laptop, oriented toward the code screen, with the face visible in three-quarter profile. Keep the IT theme obvious through code-like colored lines/curly braces on both screens and a small node diagram. Remove the big floating technology cards above the person so the window and indoor wall can occupy that background. Warm editorial hand-painted gouache illustration, soft natural shadows and subtly textured surfaces, ivory, terracotta, sage olive, dusty blue and midnight navy. Match the softer painterly finish of image 2. Balanced compact square vignette, entire room corner and workstation comfortably within the canvas, readable when displayed at 300 pixels wide. Preserve a genuine transparent outer margin beyond the ROOM VIGNETTE only, like image 2: the cream wall, window, rug and room contents remain opaque and clearly visible inside the vignette. No flat black background, no blank transparent void behind the character, no full rectangular frame, no books in the person's hands, no UI buttons, no headings, no legible text, no branding, no watermark.

Provider logos are unmodified files extracted from the official asset downloads:

- `google-dark-icon.png`: Google Sign in assets, Android + Web, PNG @4x, Dark,
  no text, pill. The widget clips the surrounding 40pt button chrome to show the
  central 20pt mark against the same dark background; no logo paths are redrawn.
  Source: https://developers.google.com/identity/branding-guidelines
  Download: https://developers.google.com/static/identity/images/signin-assets.zip
- `github-black.svg` and `github-white.svg`: GitHub Invertocat variants.
  Source: https://brand.github.com/foundations/logo
  Download: https://brand.github.com/GitHub_Logos.zip

Google and GitHub names and marks belong to their respective owners. Retain their
official proportions and colors when changing the buttons.
