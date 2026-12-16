#!/bin/bash
set -euo pipefail
mkdir -p smoke
BUNDLE=vn.kwavkkiu.langviet
UDID=""
DATA=""
MARKERS=""
collect_failure() {
    local rc=$?
    trap - EXIT
    if [[ "$rc" -ne 0 ]]; then
        echo "FAILED: simulator smoke test, exit $rc"
        if [[ -n "$UDID" ]]; then
            xcrun simctl io "$UDID" screenshot smoke/failed.png || true
            xcrun simctl spawn "$UDID" launchctl list > smoke/launchctl.txt 2>&1 || true
            xcrun simctl spawn "$UDID" log show --last 15m --style compact --predicate 'process == "LangViet" OR eventMessage CONTAINS[c] "vn.kwavkkiu.langviet" OR eventMessage CONTAINS "LangVietCI"' > smoke/runtime.log 2>&1 || true
            for dir in "$HOME/Library/Logs/DiagnosticReports" "$HOME/Library/Developer/CoreSimulator/Devices/$UDID/data/Library/Logs/CrashReporter"; do
                if [[ -d "$dir" ]]; then
                    find "$dir" -maxdepth 2 -type f \( -iname '*LangViet*.ips' -o -iname '*LangViet*.crash' \) -exec cp {} smoke/ \; || true
                fi
            done
        fi
        if [[ -n "$MARKERS" && -d "$MARKERS" ]]; then
            cp -R "$MARKERS" smoke/markers || true
            for name in event.txt langviet-stage.txt langviet-flow.txt failure.txt; do
                if [[ -s "$MARKERS/$name" ]]; then echo "--- $name ---"; cat "$MARKERS/$name"; echo; fi
            done
        fi
        if [[ -f smoke/runtime.log ]]; then
            echo '--- Relevant runtime messages ---'
            grep -iE 'LangVietCI|assert|exception|crash|terminat|UIScene|fatal|dyld|SIGABRT|jetsam|pixelFormat|Metal' smoke/runtime.log | tail -80 || true
        fi
        if [[ -f smoke/build.log ]]; then
            grep -E 'error:|BUILD FAILED' smoke/build.log | tail -30 || true
        fi
        if [[ ! -s smoke/result.txt ]]; then echo "FAILED: exit $rc" > smoke/result.txt; fi
    fi
    exit "$rc"
}
trap collect_failure EXIT
xcrun simctl list devices available -j > smoke/devices.json
UDID="$(python3 - <<'PY'
import json,subprocess
d=json.load(open('smoke/devices.json'))
choices=[x for k,v in d['devices'].items() if 'iOS' in k for x in v if x.get('isAvailable') and 'iPhone' in x['name']]
target=next((x for x in choices if 'iPhone14Pro' in x['name'].replace(' ','')),None)
if target is None:
    runtimes=[k for k in d['devices'] if 'iOS' in k]
    if runtimes:
        result=subprocess.run(['xcrun','simctl','create','LangViet iPhone 14 Pro CI','com.apple.CoreSimulator.SimDeviceType.iPhone-14-Pro',runtimes[-1]],capture_output=True,text=True)
        if result.returncode==0:target={'udid':result.stdout.strip()}
print(target['udid'] if target else choices[0]['udid'] if choices else '')
PY
)"
if [[ -z "$UDID" ]]; then echo 'FAILED: no available iPhone simulator runtime' | tee smoke/result.txt; exit 1; fi
xcrun simctl boot "$UDID" || true
xcrun simctl bootstatus "$UDID" -b
xcodebuild -project LangViet.xcodeproj -scheme LangViet -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath sim-build ARCHS="$(uname -m)" CODE_SIGNING_ALLOWED=NO build > smoke/build.log 2>&1
APP=sim-build/Build/Products/Release-iphonesimulator/LangViet.app
/usr/libexec/PlistBuddy -c 'Print :UIApplicationSceneManifest:UISceneConfigurations:UIWindowSceneSessionRoleApplication:0:UISceneDelegateClassName' "$APP/Info.plist" | tee smoke/scene-config.txt
xcrun simctl install "$UDID" "$APP"
DATA="$(xcrun simctl get_app_container "$UDID" "$BUNDLE" data)"
MARKERS="$DATA/Documents/LangVietCI"
rm -rf "$MARKERS"
echo "Using CI marker directory: $MARKERS"
SIMCTL_CHILD_LANGVIET_CI_SMOKE=1 SIMCTL_CHILD_LANGVIET_CI_HD="${LANGVIET_CI_HD:-0}" xcrun simctl launch --terminate-running-process "$UDID" "$BUNDLE" --ci-smoke | tee smoke/launch.log
start=$SECONDS
APP_PID="$(awk -F": " '/vn.kwavkkiu.langviet:/ {print $NF}' smoke/launch.log | tail -1)"
last_stage=""
last_event=""
missing=0
while (( SECONDS-start < 900 )); do
    stage="$(cat "$MARKERS/langviet-stage.txt" 2>/dev/null || true)"
    event="$(cat "$MARKERS/event.txt" 2>/dev/null || true)"
    if [[ -n "$event" && "$event" != "$last_event" ]]; then
        echo "App event: $event";last_event="$event"
    fi
    if [[ -n "$stage" && "$stage" != "$last_stage" ]]; then
        echo "App stage: $stage";last_stage="$stage"
        case "$stage" in
          lobby|waiting)
            # Screenshot must not stall the stage poll on overloaded Intel hosts.
            (xcrun simctl io "$UDID" screenshot "smoke/$stage.png" || true) </dev/null >"smoke/$stage-screenshot.log" 2>&1 & ;;
        esac
    fi
    if [[ -s "$MARKERS/failure.txt" ]]; then
        cat "$MARKERS/failure.txt" | tee smoke/result.txt
        exit 1
    fi
    if [[ -s "$MARKERS/langviet-scene-ready.txt" ]]; then
        xcrun simctl io "$UDID" screenshot smoke/battle.png
        for shot in smoke/lobby.png smoke/waiting.png smoke/battle.png; do
            [[ -s "$shot" ]] || continue
            width=$(sips -g pixelWidth "$shot" | awk '/pixelWidth:/ {print $2}')
            height=$(sips -g pixelHeight "$shot" | awk '/pixelHeight:/ {print $2}')
            if (( height > width )); then sips --rotate 270 "$shot" >/dev/null; fi
        done
        sleep 5
        [[ "$APP_PID" =~ ^[0-9]+$ ]] && kill -0 "$APP_PID"
        echo "$APP_PID $BUNDLE" > smoke/process.txt
        cp "$MARKERS/langviet-flow.txt" smoke/flow.txt
        cat "$MARKERS/langviet-scene-ready.txt" | tee smoke/result.txt
        echo
        exit 0
    fi
    if (( SECONDS-start > 15 )); then
        if [[ "$APP_PID" =~ ^[0-9]+$ ]] && kill -0 "$APP_PID" 2>/dev/null; then
            missing=0
        else
            missing=$((missing+1))
            if (( missing >= 5 )); then
                echo "FAILED: application process no longer running; last stage: $stage; last event: $event" | tee smoke/result.txt
                exit 1
            fi
        fi
    fi
    sleep 2
done
echo "FAILED: 900-second timeout; last stage: $last_stage; last event: $last_event" | tee smoke/result.txt
exit 1
