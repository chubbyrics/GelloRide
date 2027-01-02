# Notifications when the app is closed (Firebase Cloud Messaging)

1. console.firebase.google.com > Add project (Analytics can stay off).
2. Add app > Android > package name `ph.gelloride.gelloride`. Download `google-services.json`.
3. From that file, fill these in `lib/core/config.dart` (not secret):
   - firebaseApiKey = client[0].api_key[0].current_key
   - firebaseAppId = client[0].client_info.mobilesdk_app_id
   - firebaseSenderId = project_info.project_number
   - firebaseProjectId = project_info.project_id
4. Project settings > Service accounts > Generate new private key. **This file is secret.**
   Render > gelloride-api > Environment > add `FIREBASE_SERVICE_ACCOUNT` = the whole file's contents.
   Never put it in the repo or in chat.
