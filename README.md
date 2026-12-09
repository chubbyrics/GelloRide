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

## Go online (Supabase)
1. Create a project at supabase.com.
2. **SQL Editor**: paste all of `supabase/schema.sql` and Run.
3. Put the **Project URL** and **anon / publishable key** in `lib/core/config.dart`. Never the `service_role` key.
4. **Authentication > URL Configuration > Redirect URLs**: add `ph.gelloride.gelloride://login-callback`.
5. Staff accounts: have the person sign up in the app, then run in SQL Editor:
   `update profiles set role = 'driver' where id = (select id from auth.users where email = 'PERSON@EMAIL');`
   (use `'admin'` for an admin).

## Google sign-in (after Supabase)
1. In Google Cloud, set up the OAuth consent screen and create an OAuth client of type **Web application**.
2. Authorized redirect URI: the callback URL shown in Supabase under **Authentication > Providers > Google**.
3. Paste the client ID and secret into that Supabase screen and enable it. The secret never goes in this repository.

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
