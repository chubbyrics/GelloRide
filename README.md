# GelloRide

Customer app for **sakay**, **pabili** and **padala** in Southern Leyte. Flutter, Android first, iOS ready later.

## Install the test app on Android
1. Open this repository's **Releases** page on your phone.
2. Download `GelloRide.apk` from the newest build.
3. Open it and allow "Install unknown apps" when asked.

If it will not install over an older test build, uninstall that one first.

## Demo mode vs online
With no database set, the app runs in **demo mode**: everything stays on one phone.
Customer: sign up with any email. Driver: `driver` / `driver123`. Admin: `admin` / `admin123`.

## Go online (Firebase)
1. Create a project at console.firebase.google.com.
2. **Build > Authentication > Get started**: enable **Email/Password** and **Google**.
3. **Build > Firestore Database > Create database** (production mode, any region).
4. **Firestore > Rules**: paste all of `firestore.rules` and **Publish**.
5. **Project settings > Your apps > Add app > Android**. Package name: `ph.gelloride.gelloride`. Skip the download and the remaining steps, but add the **SHA-1 and SHA-256** shown in the latest GitHub release notes (Project settings > the Android app > Add fingerprint).
6. On that screen copy **API key**, **App ID**, **Sender ID** and **Project ID** into `lib/core/config.dart`. These are not secrets.
7. Staff accounts: have the person sign up in the app first. Then in **Firestore > users > (their id)** change `role` to `driver` or `admin`. Find their id under Authentication > Users.

The signing key used for test builds is kept in GitHub's cache. If GitHub ever clears it, the fingerprints change and you must add the new ones.

## Rider tracking
When a driver accepts a booking, the driver's app starts sharing GPS (about every 8 seconds, also with the screen off) until the booking is completed or cancelled. The customer taps **Track rider** in Activity to see the rider on the map with a distance and arrival time to the pickup point.
- Needs Firebase set up, and the updated `firestore.rules` published (it adds `driver_locations`).
- The driver must allow location access and keep GPS on.
- In demo mode the customer sees a simulated rider, so the screen can be checked on one phone.
- Arrival time comes from the route server, or a rough 25 km/h guess if it is unavailable.

## Payments
Cash, GCash and Maya are choices recorded on the booking. The customer pays the rider or your number directly. Collecting money inside the app needs a payment gateway and a server.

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
- Fare: road distance priced with the rate in `config.dart`, shown with a breakdown before booking.
- Bookings: saved online with a copy for viewing offline. Booking with no internet falls back to a text message.
- The fare is calculated on the phone, so check it before charging.
- Meter: GPS distance and waiting time. A guide, not a certified meter.

## Run locally
```
./tool/setup_platforms.sh
flutter pub get
flutter run
```
