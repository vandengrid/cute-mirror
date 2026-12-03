# camera-mirror — guide for Claude

**Cute Mirror** — the task folder / package id stays the stable technical name `camera-mirror` /
`camera_mirror`; "Cute Mirror" is the app's display name everywhere a user sees it (window title,
store listing, home-screen label). See [README.md](README.md) for the customer-facing pitch — this
file is for working on the code itself.

## Orientation

- `lib/main.dart` — the entire app, one file, one screen.
  - `availableCameras()` picks the first camera, a `CameraController` streams the preview, and a
    `Transform` with `scale(-1, 1, 1)` does the horizontal flip when mirrored is on (the default).
    One `FilledButton` toggles it.
  - Zoom: the preview sits inside a fixed-size virtual canvas (`_virtualCanvas`, 1600×900) wrapped in
    an `InteractiveViewer` (`minScale: 1.0`, `maxScale: 6.0`, `trackpadScrollCausesScale: true`) —
    mouse wheel (desktop) and pinch (touch) both zoom anchored to the pointer/pinch point for free,
    no manual focal-point math. The fixed canvas keeps the zoom stable across window resizes: without
    it, `InteractiveViewer`'s matrix (anchored to the child's own size) gets invalidated the instant
    the preview resizes with the window. An outer `FittedBox(fit: BoxFit.cover)`, wrapped in
    `Positioned.fill`, scales that canvas to fill the window edge-to-edge — the `Positioned.fill` is
    load-bearing: a bare `Stack` child only gets loose constraints, so `FittedBox` sizes itself to its
    child's natural size (clamped down if too big, never stretched up), which silently reintroduces a
    letterbox gap on any window whose aspect ratio doesn't match the canvas.
  - A `TransformationController` tracks the live scale; past `1.0` an "Actual size" button appears
    next to the mirror toggle to reset it.
  - Theme: `ColorScheme.fromSeed()` alone put a deep, saturated purple/pink on the buttons regardless
    of how pale the seed color was (Material 3 optimizes `primary`'s tone for contrast, not for
    matching the seed's lightness). `primary`/`primaryContainer` are pinned directly to the icon's
    exact pastel pink (`#FCD5D2`), with `onPrimary`/`onPrimaryContainer` set to the icon's own
    dark-brown outline color (`#3C140A`) for contrast — same two colors the icon art is built from.
- Built with the official [`camera`](https://pub.dev/packages/camera) plugin. On Windows this needs
  the federated implementation **`camera_windows`** added explicitly — the `camera` package does not
  pull it in automatically the way it does for Android/iOS/web.

## Running it

Windows desktop support + the `camera_windows` plugin both need **Developer Mode** enabled
(`Settings → For developers`) so Flutter can create the symlinks its Windows build uses — one-time,
per machine.

```powershell
# from this folder
flutter pub get
flutter run -d windows          # debug, hot-reload
# or
flutter build windows --release
.\build\windows\x64\runner\Release\camera_mirror.exe
```

Web builds too (`flutter build web`, verified) — no extra SDK needed. Android, iOS, and macOS
platforms are scaffolded and named, but **not build-verified on this machine**: Android needs the
Android SDK (not installed here), and iOS/macOS both need Xcode, which only runs on a Mac — neither
is possible on Windows. Install what's missing + `flutter doctor` to confirm before shipping to
those stores.

## Display name, everywhere

"Cute Mirror" is set per platform in:

| Platform | File | Field(s) |
|---|---|---|
| Windows | `windows/runner/main.cpp` | window title string |
| Windows | `windows/runner/Runner.rc` | `FileDescription`, `ProductName` |
| Android | `android/app/src/main/AndroidManifest.xml` | `android:label` |
| iOS | `ios/Runner/Info.plist` | `CFBundleDisplayName`, `CFBundleName` |
| macOS | `macos/Runner/Configs/AppInfo.xcconfig` | `PRODUCT_NAME` (also the window title) |
| Web | `web/index.html` | `<title>`, `apple-mobile-web-app-title` meta |
| Web | `web/manifest.json` | `name`, `short_name` |
| All | `lib/main.dart` | `MaterialApp.title` |

## App icon

Source art: a flower-shaped pink hand-mirror illustration, tightly cropped, on its own brand-pink
background (`#FCD5D2`, sampled straight from the art). Regenerating it is a one-off script (not
checked in): key the pink to transparency via **border flood-fill** (seed from the four corners +
edge midpoints, not a global color-key, so same-colored interior pixels like the glass highlight
survive since they're walled off from the border by the opaque rim) with a softened, anti-aliased
alpha edge, then render every size every platform needs straight into place.

| Destination | Master used | Why |
|---|---|---|
| `windows/runner/resources/app_icon.ico` (16–256px) | transparent | OS chrome shows through fine |
| `web/favicon.ico` + `web/favicon.png` | transparent | same |
| `web/icons/Icon-{192,512}.png` (manifest "any" purpose) | transparent | same |
| `web/icons/Icon-maskable-{192,512}.png` | **solid pink bg** | OS may crop to a circle/squircle — transparent corners would show through as holes |
| `android/app/src/main/res/mipmap-*/ic_launcher.png` (48–192px) | **solid pink bg** | legacy (pre-API-26) launcher icon convention expects opaque |
| `ios/Runner/Assets.xcassets/AppIcon.appiconset/*.png` (20–1024px) | **solid pink bg** | Apple **rejects** an alpha channel on the 1024 App Store marketing icon |
| `macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_*.png` (16–1024px) | transparent | opposite convention from iOS — macOS does **not** mask the icon itself, so it must already look like a finished, padded object; a flush opaque square would look like a giant square swatch sitting on the Dock |

### Android adaptive icon (API 26+)

A real two-layer adaptive icon on top of the legacy fallback above, so every launcher (circle,
squircle, whatever shape a given phone/theme uses) masks it cleanly instead of getting a plain square:

- `android/app/src/main/res/values/ic_launcher_background.xml` — solid `#FCD5D2` color layer
- `android/app/src/main/res/mipmap-anydpi-v26/ic_launcher.xml` (+ `ic_launcher_round.xml`) — points
  the OS at that background color + a foreground drawable
- `android/app/src/main/res/mipmap-*/ic_launcher_foreground.png` (108–432px per density) — the
  transparent-keyed glyph scaled to **66%** of its canvas and centered, Android's adaptive-icon safe
  zone, so no launcher's mask shape clips a petal or sparkle. Verified by simulating a circular crop
  (the tightest common shape) over the largest layer — nothing touched the edge.

`AndroidManifest.xml` needs no change: Android 8+ prefers `mipmap-anydpi-v26/ic_launcher.xml`
automatically and older versions fall back to the plain per-density PNG beneath it.

## Conventions

- Windows is the primary, actually-run target — Android/iOS/macOS/web are scaffolded and themed for
  future builds, not actively developed against yet.
- Keep it simple: this is a one-screen utility, not a growing app. If it grows features beyond
  "show the camera, toggle mirror, zoom," reconsider whether it still belongs as one file.
- Keep [README.md](README.md) short and customer-facing — implementation detail belongs here instead.
