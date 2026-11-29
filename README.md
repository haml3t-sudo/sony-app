# FilmLab: Sony A6700 → iPhone / iPad

Native iOS app (UIKit, iOS 12+). It receives photos straight from the Sony A6700 over Wi-Fi with the camera's built-in **FTP Transfer** feature. You then apply film simulations, add a frame, EXIF caption and watermark, and send the result to the other device.

## Features
- **Built-in FTP server**: the camera sends to the iPad/iPhone directly, no computer needed. New photos open automatically.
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

## Camera setup (A6700)
MENU → Network → FTP Transfer Func. → Server Setting → Server 1:
- Host: the IP address shown in the app (top left / Settings)
- Secure Protocol: **Off** · Port: **2121** · Passive Mode: **On**
- User / password: `sony` / `a6700` (can be changed in Settings)
- Transfer target: **JPEG** (RAW is not processed)

Turn on Auto FTP Transfer and every shot arrives on the device immediately. The camera and the device must be on the same Wi-Fi network. When outdoors, turn on Personal Hotspot on the iPhone and connect both the camera and the iPad to it.
The app must stay open with the screen on, because iOS closes the server in the background.

## Development
```
brew install xcodegen && xcodegen generate && open FilmLab.xcodeproj
```
CI builds with Xcode 16.x (still allows an iOS 12 target).
