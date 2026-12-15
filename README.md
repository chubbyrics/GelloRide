# GelloRide

Customer app for **sakay**, **pabili** and **padala** in Southern Leyte. Flutter, Android first, iOS ready later.

## Install the test app on Android
1. Open this repository's **Releases** page on your phone.
2. Download `GelloRide.apk` from the newest build.
3. Open it and allow "Install unknown apps" when asked.

If it will not install over an older test build, uninstall that one first.

## Demo mode vs online
With `apiUrl` empty in `lib/core/config.dart`, the app runs in **demo mode**: everything stays on one phone.
Customer: sign up with any email. Driver: `driver` / `driver123`. Admin is on the website only (see below), which needs the server.

## Go online (PostgreSQL server)
The server lives in `api/` (NestJS + PostgreSQL). See `api/README.md` to run and deploy it.
1. Deploy the server and open `https://YOUR-SERVER/health`. It should say `{"ok":true}`.
2. Put that address in `apiUrl` in `lib/core/config.dart` (no slash at the end), push, install the new build.
3. The first admin is created from `ADMIN_EMAIL` and `ADMIN_PASSWORD` on the server.
4. Drivers sign up with **Driver login > New driver? Apply here**, then an admin approves them on the admin website.

## Admin website
Admins use a website, not the phone app. It lives in `admin_web/` and is published free with GitHub Pages at `https://chubbyrics.github.io/GelloRide/` (one-time: **Settings > Pages > Source: GitHub Actions**).
1. On the server set `CORS_ORIGIN=https://chubbyrics.github.io` so the website is allowed to talk to it.
2. Open the website, type the server address, and log in with `ADMIN_EMAIL` / `ADMIN_PASSWORD`.
3. It shows stats, lets you approve or suspend drivers, and lists bookings, including paid-but-cancelled ones that need a refund.
You can also put the address in `admin_web/config.js` so you don't type it.

**Google sign-in:** in Google Cloud console create OAuth client IDs: an **Android** client (package `ph.gelloride.gelloride` and the SHA-1 from the release notes) and a **Web application** client. Put the Web client ID in `googleServerClientId` (config.dart) and in `GOOGLE_CLIENT_ID` on the server.

**Payments (PayMongo):** set the PayMongo keys on the server, create the webhook (`POST /webhooks/paymongo`, event `checkout_session.payment.paid`), then set `payMongoEnabled = true`. Test with test keys first. Rates live in `lib/core/config.dart` and `api/src/rates.ts`; change both.

**Live tracking** uses the server: the rider app sends its position about every 8 seconds, and the customer's app asks for it every 6 seconds. There are no phone push alerts yet; lists refresh every 15 seconds.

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
- Bookings: saved on the server. Booking with no internet falls back to a text message.
- The server recalculates every fare, so a phone cannot send a lower price.
- Meter: GPS distance and waiting time. A guide, not a certified meter.

## Run locally
```
./tool/setup_platforms.sh
flutter pub get
flutter run
```
