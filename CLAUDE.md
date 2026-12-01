# FilmLab: Sony a6700 → iPhone / iPad

A native iOS app (UIKit, Swift 5, **iOS 12.0+**). It receives photos from a Sony a6700 over the camera's **Wi-Fi Direct** network and applies film simulation, frame, EXIF caption and watermark. It sends the result to another device or saves it to Photos.

- Repo: https://github.com/haml3t-sudo/sony-app (`main`)
- Target devices: iPad Air 1 (iOS 12.5.8), iPhone 11 (iOS 18.7.8)
- Reference: a video of a similar app the user shared (`~/Downloads/Teşekkürler ChatGPT ve Gemini 2 -D.mp4`)

## Status (2026-11-29)
- Installed on the iPhone 11 with Sideloadly. The user said it "works quite well". Not yet tested on the iPad Air 1.
- The PTP/IP client was tested end to end only against our own simulator (10 rapid shots, an interrupted transfer, camera off/on → 14/14 byte-identical).
- If the link fails on the real camera, ask for a screenshot of Settings → "Bağlantı günlüğü" (connection log).

## Key facts and decisions
- **The a6700 has no FTP transfer.** Its help guide has no FTP menu. Do not take FTP guides for other Alpha models as evidence. An earlier FTP server attempt was dropped for this reason.
- Photo intake uses **PC Remote + PTP/IP** (TCP 15740). The iPad/iPhone joins the camera's `DIRECT-…` Wi-Fi and connects as the initiator.
  - Handshake: InitCommand/InitEvent → OpenSession → GetDeviceInfo → Sony SDIO `0x9201`(1,2) / `0x9202`(0xC8, fallback 0x12C) / `0x9201`(3).
  - New shot: event `0xC201` or property `0xD215` (>0x8000) → `GetObjectInfo`/`GetObject` on handle `0xFFFFC001`. If 0x9209 cannot be parsed, it polls every 3 s.
  - Writes to a `.part` file, verifies the size, then renames. Duplicates (same name and size) are skipped. Reconnects automatically every ~2 s.
- Required camera settings: Access Authen. **Off** (SSH authentication is not supported), Still Img. Save Dest. Dest.+Camera, RAW+J JPEG Only, PC Remote On. The camera must not be connected to a phone (Creators' App) at the same time.
- iOS drops the link when the app is in the background or the screen locks, so `isIdleTimerDisabled` keeps the screen on. The link restarts in `applicationDidBecomeActive`.
- Device-to-device sending: MultipeerConnectivity (`filmlab-share`, encryption `.required`).
- Film engine (`FilmEngine.swift`): Core Image with a 32³ `CIColorCubeWithColorSpace` LUT per preset. The original file is never modified. Edits are stored per photo in UserDefaults (`EditSettings`); decoding is tolerant, so settings saved by older versions keep working.
  - 23 films in 4 categories: Renkli, Slayt, Sinema, S/B. There are also 7 "Retro" camera bundles (`RetroPreset`: film + effects + frame in one tap).
  - Dehancer-inspired: halation (red highlight glow), bloom, procedural grain weighted to midtones with chroma grain, a subtractive CMY colour head, and a print-film stage ("Sinema baskı" / "Sıcak kâğıt").
  - Dazz-inspired: light leak, dust and scratches, an orange date stamp from the EXIF date, a sprocketed "Negatif" border, and Polaroid.
  - Leak position and dust pattern are seeded from the filename, so preview and export match.
  - No proprietary LUTs, camera names or assets from Dehancer or Dazz are used. All looks are our own approximations.
- No iOS 13+ APIs (SF Symbols, UIScene, UIAction, SwiftUI, Combine, async/await). Icons are drawn in code in `UIKitHelpers.swift`.

## Files
- `FilmLab/Sources/PTPIP.swift`: packets, ByteReader/Writer, blocking socket (NWConnection)
- `FilmLab/Sources/CameraLink.swift`: session, Sony handshake, event listening, download, reconnect, log
- `FilmEngine.swift` (presets, LUT, pipeline), `FrameRenderer.swift` (frame, caption, export)
- `EditorViewController.swift` (main screen), `GalleryViewController.swift`, `SendViewController.swift`, `SettingsViewController.swift`
- `PhotoStore.swift` (Documents/Kamera, Documents/Gelen, AppSettings), `PeerShare.swift`, `PhotoInfo.swift` (EXIF), `Net.swift`

## Build and install
- This Mac has no Xcode and little free disk space (~3.6 GB). Do not build locally.
- Type-check: Catalyst SDK
  `swiftc -typecheck -swift-version 5 -sdk "$(xcrun --show-sdk-path)" -target arm64-apple-ios14.0-macabi -Fsystem "$SDK/System/iOSSupport/System/Library/Frameworks" ... FilmLab/Sources/*.swift`
  This does not catch iOS 12 availability problems. Check those by hand.
- Each push to `main` makes GitHub Actions (`.github/workflows/build-ipa.yml`, `macos-15`, Xcode 16) build an unsigned IPA. The `FilmLab-ipa` artifact is attached to the run.
  - `macos-14` (Xcode 15) has been retired. The Xcode 16 build was checked: `minos 12.0`, arm64, Swift runtime libs embedded.
- Install: Sideloadly + free Apple ID (re-sign every 7 days). On iOS 16+ turn on Developer Mode, trust the profile, and allow Local Network access.
- Sideloadly is not signed by Apple. Gatekeeper blocks it until you use Settings → Privacy & Security → "Open Anyway".

## Photos shot while the app was closed
- PC Remote only delivers shots taken while the link is up. The camera's Fn "send to smartphone" uses Sony Creators' App, a closed protocol that FilmLab cannot receive. On the camera this gives "Yürütülemiyor" (cannot execute) while PC Remote is active.
- Gallery → "İçe aktar" imports from Photos (PHPicker on iOS 14+, UIImagePickerController on iOS 12) or from Files. The original bytes are copied, so EXIF is kept. Duplicates (same name and size) are skipped.

## Automatic Wi-Fi join
- `WifiJoiner` (NEHotspotConfiguration) uses the SSID and password entered once in Settings. It joins the camera network when the app comes to the foreground and when no camera answers (throttled to every 20 s).
- It needs the `com.apple.developer.networking.HotspotConfiguration` entitlement. CI ad-hoc signs the app with `FilmLab/FilmLab.entitlements` so Sideloadly can carry the entitlement over.
- Not verified: whether a free Apple ID (Personal Team) grants this entitlement. If it does not, the error is shown in Settings and the log, and the user joins manually.

## Bluetooth diagnostic (2026-12-01, not yet run on hardware)
- Goal: transfer while the iPhone is locked, no Wi-Fi Direct menu each time. Feasibility not proven. Research, test plan and decision points: `docs/ble-arastirma.md`.
- `BLEDiag.swift` / `BLEDiagViewController.swift` (Settings → "Bluetooth teşhisi"): discover, read, subscribe, persistent log. Only write is the `CC08=01` experiment behind a confirmation dialog (seen on an α7C II, not verified on the a6700). Never log SSID/password.
- `bluetooth-central` background mode + state restoration. No silent-audio or black-screen workaround (user's plan rejects it).
- `CameraLink` sessions now run on one serial queue; the old stop/start race (stale worker closing the new session) was reproduced against a fake camera and is fixed.
- UIStackView: set `isHidden` only when the value changes inside animations (editor panels got stuck otherwise).

## Open items / known issues
- Test on the iPad Air 1: launch, memory use with "Full" export size, and a real a6700 shutter press.
- "Save to Photos" re-encodes the JPEG through `UIImage`, so EXIF is lost (`SendViewController`).
- `FilmEngine.histogram` exists but is not used in the UI. The per-photo `lensOverride` field has no UI.
- The "256-bit" text in the send screen is unproven; change it to "şifreli".
- Turkish camera menu names in the setup text are guesses and may differ from the real menu.
