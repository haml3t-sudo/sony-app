# FilmLab: Sony A6700 → iPhone / iPad

Native iOS app (UIKit, iOS 12+). It receives photos straight from the Sony A6700 over the camera's own **Wi-Fi Direct** network, using the camera's **PC Remote** mode (PTP/IP, TCP 15740). The a6700 has no FTP transfer feature. You then apply film simulations, add a frame, EXIF caption and watermark, and send the result to the other device.

## Features
- **PC Remote client (PTP/IP)**: the iPad joins the camera's `DIRECT-…` Wi-Fi and connects. When you press the camera's shutter, the shot is downloaded and opens automatically. Shots taken while the link was down are fetched on reconnect. Incomplete transfers are discarded and fetched again, and duplicates are skipped.
- **Film simulations**: Portra 400, Gold 200, Ektar 100, 800T, 400D, Vista 200, Metropolis, Acros 100, Tri-X 400, Double-X, HP5 Plus, Leica Mono.
- Settings: film strength, grain and grain size, exposure, white balance, tint, contrast, saturation, shadows, highlights, vignette.
- **Frame**: white, black, Polaroid or none. EXIF caption (camera · lens · film · shutter · aperture · ISO) and a **watermark**.
- Press and hold the image to see the original. Swipe left or right to move between photos.
- **Send**: encrypted transfer to a nearby iPhone/iPad running the app (MultipeerConnectivity, works without internet). You can also save to Photos or share with AirDrop.
- Originals are in the Files app under FilmLab → Kamera / Gelen.

## Getting the IPA
No Xcode is needed on the Mac. GitHub Actions builds the IPA:
1. Push this folder to a GitHub repo (`main` branch).
2. Open Actions → **Build IPA**. When it finishes, download the `FilmLab-ipa` artifact (zip → `FilmLab.ipa`).
3. Install it with **Sideloadly** (free Apple ID is enough): connect the iPad/iPhone with a cable, drag in the IPA and sign in with your Apple ID.
   - On the device: Settings → General → VPN & Device Management → trust the developer.
   - With a free Apple ID the app must be re-signed every **7 days** (same steps in Sideloadly). A paid developer account gives 1 year.

## Camera setup (A6700, once)
1. MENU → Network → Network Option → Access Authen. Settings → **Access Authen.: Off**. This app does not implement Sony's SSH-based authentication.
2. MENU → Network → Cnct./PC Remote → Remote Shoot Setting:
   - Still Img. Save Dest.: **Dest.+Camera**
   - Save Image Size: Original or 2M
   - RAW+J Save Image: **JPEG Only**
3. MENU → Network → Cnct./PC Remote → PC Remote Function → **PC Remote: On** → Wi-Fi Direct Info. Note the SSID and password shown.
4. On the iPad: Settings → Wi-Fi → join `DIRECT-…`. The password is entered once.
5. Open the app. The dot turns green and shows "ILCE-6700 bağlı". Press the camera's shutter and the photo appears.

The camera must not be connected to a smartphone (Creators' App) at the same time. The app must stay open with the screen on. If the camera IP is not found automatically, enter it in Settings. The connection log is shown in Settings.

**Status:** the PTP/IP client is tested only against a local simulator (`scratchpad`). It has not been tested on a real a6700.

## Development
```
brew install xcodegen && xcodegen generate && open FilmLab.xcodeproj
```
CI builds with Xcode 16.x (still allows an iOS 12 target).
