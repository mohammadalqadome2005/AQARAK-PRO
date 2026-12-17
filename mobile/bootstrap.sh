#!/usr/bin/env bash
set -euo pipefail
src="$(cd "$(dirname "$0")" && pwd)"
out="${1:?Specify a new output directory}"
test ! -e "$out"
flutter create --platforms=android,ios --org com.aqarak --project-name aqarak_mobile "$out"
cp "$src/pubspec.yaml" "$out/pubspec.yaml"
rm -f "$out/test/widget_test.dart"
cp "$src"/lib/*.dart "$out/lib/"
cp "$src"/test/*.dart "$out/test/"
python3 - "$out" <<'PY'
from pathlib import Path
import sys
p=Path(sys.argv[1])
f=p/'android/app/src/main/AndroidManifest.xml'
s=f.read_text()
permissions=''.join('<uses-permission android:name="android.permission.%s" />\n'%x for x in ['INTERNET','CAMERA','RECORD_AUDIO','ACCESS_NETWORK_STATE','CHANGE_NETWORK_STATE','MODIFY_AUDIO_SETTINGS'])
s=s.replace('<application',permissions+'<application',1).replace('android:label="aqarak_mobile"','android:label="AQARAK"')
f.write_text(s)
for f in [p/'android/app/build.gradle.kts',p/'android/app/build.gradle']:
 if f.exists(): f.write_text(f.read_text().replace('minSdk = flutter.minSdkVersion','minSdk = 23').replace('minSdkVersion flutter.minSdkVersion','minSdkVersion 23'))
f=p/'ios/Runner/Info.plist'
s=f.read_text().replace('<dict>','<dict>\n<key>NSCameraUsageDescription</key><string>Camera for AQARAK video calls</string>\n<key>NSMicrophoneUsageDescription</key><string>Microphone for AQARAK calls</string>',1)
f.write_text(s)
PY
