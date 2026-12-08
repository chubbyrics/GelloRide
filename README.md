# GelloRide

Customer app for **sakay**, **pabili** and **padala** in Southern Leyte. Flutter, Android first, iOS ready later.

## Install the test app on Android
1. Open this repository's **Releases** page on your phone.
2. Download `GelloRide.apk` from the newest build.
3. Open it and allow "Install unknown apps" when asked.

Uninstall the older test build first: each build is signed with a new temporary key.

## Before launch
- Set your Messenger page, booking number and **real prices** in `lib/core/config.dart`.
- Replace the free OpenStreetMap tile, search and routing servers with a paid or self-hosted provider. They are for testing and light use only.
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
