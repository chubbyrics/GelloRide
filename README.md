# GelloRide

Customer app for **sakay**, **pabili** and **padala** in Southern Leyte. Flutter, Android first, iOS ready later.

## Install the test app on Android
1. Open this repository's **Releases** page on your phone.
2. Download `GelloRide.apk` from the newest build.
3. Open it and allow "Install unknown apps" when asked.

Uninstall the older test build first: each build is signed with a new temporary key.

## Logins (demo)
- Passenger / customer: create an account in the app (saved on that phone only).
- Driver: `driver` / `driver123`
- Admin: `admin` / `admin123`

These are for testing the screens. Real accounts need a server.

## Google Maps (optional)
Without a key the app uses OpenStreetMap. To use Google Maps:
1. Make this repository private (the key ends up inside the APK).
2. In Google Cloud, enable billing, then **Maps SDK for Android**, **Places API (New)** and **Routes API**.
3. Create an API key, limit it to those three APIs and set daily quota caps.
4. Here: **Settings > Secrets and variables > Actions > New repository secret**, name `MAPS_API_KEY`.
5. **Actions > Build Android APK > Run workflow**.

## Before launch
- Set your Messenger page, booking number and **real prices** in `lib/core/config.dart`.
- Add a Google Maps key (above) or another paid provider. The free OpenStreetMap servers are for testing only.
- Create a permanent signing key (needed for Play Store and for updating without uninstalling).
- Check local rules for motorcycle ride-hailing and fares (LTO / LTFRB / LGU).
- iOS needs a Mac or macOS CI and an Apple Developer account.

## How it works
- Fare estimate: road distance between two points, priced with the rate in `config.dart`.
- Meter: adds up GPS distance and waiting time. It is a guide, not a certified meter.
- Booking: the app writes the booking message, and the customer sends it by Messenger or text. There is no server or rider app yet.

## Run locally
```
./tool/setup_platforms.sh
flutter pub get
flutter run
```
