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
             'POST_NOTIFICATIONS']
    perms = ''.join(
        f'    <uses-permission android:name="android.permission.{n}"/>\n'
        for n in names)
    assert '<application' in text
    text = text.replace('<application', perms.lstrip() + '    <application', 1)
text = re.sub(r'android:label="[^"]*"', 'android:label="GelloRide"', text, count=1)
# Lets Google sign-in and email links return to the app.
if 'login-callback' not in text:
    link = '''    <intent-filter>
                <action android:name="android.intent.action.VIEW"/>
                <category android:name="android.intent.category.DEFAULT"/>
                <category android:name="android.intent.category.BROWSABLE"/>
                <data android:scheme="ph.gelloride.gelloride" android:host="login-callback"/>
            </intent-filter>
        </activity>'''
    assert '</activity>' in text
    text = text.replace('    </activity>', link, 1) if '    </activity>' in text else text.replace('</activity>', link, 1)

key = os.environ.get('MAPS_API_KEY', '').strip()
if key and 'com.google.android.geo.API_KEY' not in text:
    assert re.fullmatch(r'[A-Za-z0-9_-]+', key), 'MAPS_API_KEY looks wrong'
    meta = ('    <meta-data android:name="com.google.android.geo.API_KEY" '
            f'android:value="{key}"/>\n    </application>')
    text = text.replace('</application>', meta, 1)
manifest.write_text(text)

info = pathlib.Path('ios/Runner/Info.plist')
data = plistlib.loads(info.read_bytes())
data['CFBundleDisplayName'] = 'GelloRide'
data['NSLocationWhenInUseUsageDescription'] = (
    'GelloRide uses your location to set pickup points and run the fare meter.')
data['UIBackgroundModes'] = ['location']
data['CFBundleURLTypes'] = [{'CFBundleURLSchemes': ['ph.gelloride.gelloride']}]
info.write_bytes(plistlib.dumps(data))
PY

# App icon (needs ImageMagick; skipped if not installed).
if command -v convert >/dev/null; then
  for pair in mdpi:48 hdpi:72 xhdpi:96 xxhdpi:144 xxxhdpi:192; do
    convert assets/images/icon.png -resize "${pair#*:}x${pair#*:}" \
      "android/app/src/main/res/mipmap-${pair%:*}/ic_launcher.png"
  done
fi

# Android's release lint crashes on the Google Maps plugin, so skip that step.
gradle=android/build.gradle.kts
if ! grep -q lintVital "$gradle"; then
  cat >> "$gradle" <<'KTS'

subprojects {
    tasks.matching { it.name.startsWith("lintVital") }.configureEach { enabled = false }
}
KTS
fi
