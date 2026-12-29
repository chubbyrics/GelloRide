#!/usr/bin/env bash
# Creates the android/ and ios/ folders and applies GelloRide settings.
set -euo pipefail
cd "$(dirname "$0")/.."
flutter create --platforms=android,ios --org ph.gelloride --project-name gelloride .

python3 - <<'PY'
import os, pathlib, plistlib, re

manifest = pathlib.Path('android/app/src/main/AndroidManifest.xml')
text = manifest.read_text()
if 'ACCESS_FINE_LOCATION' not in text:
    names = ['INTERNET', 'ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION',
             'FOREGROUND_SERVICE', 'FOREGROUND_SERVICE_LOCATION', 'WAKE_LOCK',
             'POST_NOTIFICATIONS', 'USE_BIOMETRIC']
    perms = ''.join(
        f'    <uses-permission android:name="android.permission.{n}"/>\n'
        for n in names)
    assert '<application' in text
    text = text.replace('<application', perms.lstrip() + '    <application', 1)
text = re.sub(r'android:label="[^"]*"', 'android:label="GelloRide"', text, count=1)
key = os.environ.get('MAPS_API_KEY', '').strip()
if key and 'com.google.android.geo.API_KEY' not in text:
    assert re.fullmatch(r'[A-Za-z0-9_-]+', key), 'MAPS_API_KEY looks wrong'
    meta = ('    <meta-data android:name="com.google.android.geo.API_KEY" '
            f'android:value="{key}"/>\n    </application>')
    text = text.replace('</application>', meta, 1)
manifest.write_text(text)

# The fingerprint prompt needs a FragmentActivity, and an AppCompat theme on
# Android 8 and older.
activities = list(pathlib.Path('android/app/src/main/kotlin').rglob('MainActivity.kt'))
assert len(activities) == 1, 'MainActivity.kt not found'
code = activities[0].read_text()
if 'FlutterFragmentActivity' not in code:
    assert 'FlutterActivity' in code
    activities[0].write_text(code.replace('FlutterActivity', 'FlutterFragmentActivity'))
for styles in pathlib.Path('android/app/src/main/res').glob('values*/styles.xml'):
    xml = styles.read_text()
    xml = re.sub(r'(<style name="LaunchTheme" parent=")[^"]*(")',
                 r'\1Theme.AppCompat.DayNight.NoActionBar\2', xml)
    styles.write_text(xml)

info = pathlib.Path('ios/Runner/Info.plist')
data = plistlib.loads(info.read_bytes())
data['CFBundleDisplayName'] = 'GelloRide'
data['NSLocationWhenInUseUsageDescription'] = (
    'GelloRide uses your location to set pickup points and run the fare meter.')
data['NSFaceIDUsageDescription'] = 'GelloRide uses Face ID to unlock the app.'
data['UIBackgroundModes'] = ['location']
data['NSCameraUsageDescription'] = 'GelloRide uses the camera for your selfie and driver license photo.'
data['NSPhotoLibraryUsageDescription'] = 'GelloRide lets you choose a photo of your driver license.'
info.write_bytes(plistlib.dumps(data))
PY

# App icon from assets/images/icon.png (adaptive icon on Android).
flutter pub get
dart run flutter_launcher_icons

# Android's release lint crashes on the Google Maps plugin, so skip that step.
gradle=android/build.gradle.kts
if ! grep -q lintVital "$gradle"; then
  cat >> "$gradle" <<'KTS'

subprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }
}
KTS
fi

# flutter_local_notifications needs Java core-library desugaring on Android.
app_gradle=android/app/build.gradle.kts
if [ -f "$app_gradle" ] && ! grep -q coreLibraryDesugaring "$app_gradle"; then
  python3 - "$app_gradle" <<'PY'
import re, sys
p = sys.argv[1]
t = open(p).read()
assert 'compileOptions {' in t, 'compileOptions block not found'
t = t.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
t += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
open(p, 'w').write(t)
PY
fi

# AppCompat themes, used by the fingerprint prompt.
if [ -f "$app_gradle" ] && ! grep -q 'androidx.appcompat' "$app_gradle"; then
  printf '\ndependencies {\n    implementation("androidx.appcompat:appcompat:1.7.0")\n}\n' >> "$app_gradle"
fi
