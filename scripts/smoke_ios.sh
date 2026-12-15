#!/bin/bash
set -euo pipefail
mkdir -p smoke
xcrun simctl list devices available -j > smoke/devices.json
UDID="$(python3 - <<'PY'
import json
d=json.load(open('smoke/devices.json'))
choices=[x for k,v in d['devices'].items() if 'iOS' in k for x in v if x.get('isAvailable') and 'iPhone' in x['name']]
print(choices[0]['udid'] if choices else '')
PY
)"
if [[ -z "$UDID" ]]; then
  echo 'SKIPPED: no available iPhone simulator runtime' | tee smoke/result.txt
  exit 0
fi
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcodebuild -project LangViet.xcodeproj -scheme LangViet -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath sim-build ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO build > smoke/build.log 2>&1
APP=sim-build/Build/Products/Release-iphonesimulator/LangViet.app
BUNDLE=vn.kwavkkiu.langviet
xcrun simctl install "$UDID" "$APP"
DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)"
rm -f "$DATA/tmp/langviet-scene-ready.txt" "$DATA/tmp/langviet-stage.txt" "$DATA/tmp/langviet-flow.txt"
xcrun simctl launch "$UDID" "$BUNDLE" --ci-smoke | tee smoke/launch.log
for i in $(seq 1 180); do
    stage="$(cat "$DATA/tmp/langviet-stage.txt" 2>/dev/null || true)"
    case "$stage" in
      data|login|lobby|queue|match-loading|waiting)
        if [[ ! -e "smoke/$stage.png" ]]; then xcrun simctl io "$UDID" screenshot "smoke/$stage.png" || true; fi ;;
    esac
    if [[ -s "$DATA/tmp/langviet-scene-ready.txt" ]]; then
        xcrun simctl io "$UDID" screenshot smoke/battle.png
        sleep 5
        xcrun simctl spawn "$UDID" launchctl list | grep -F "$BUNDLE" > smoke/process.txt
        cp "$DATA/tmp/langviet-flow.txt" smoke/flow.txt
        cat "$DATA/tmp/langviet-scene-ready.txt" | tee smoke/result.txt
        exit 0
    fi
    sleep 1
done
xcrun simctl io "$UDID" screenshot smoke/failed.png || true
xcrun simctl spawn "$UDID" log show --last 3m --predicate 'process == "LangViet" OR eventMessage CONTAINS "vn.kwavkkiu.langviet"' > smoke/runtime.log 2>&1 || true
echo 'FAILED: first frame and 3-second battle marker not reached' | tee smoke/result.txt
exit 1
