# Làng Việt v0.6

Native iOS Battle Royale prototype for offline play against AI. The v0.6 integration adds real weapon and item meshes, recorded audio, inventory and map overlays, crouch/prone pose fallbacks, jump collision, shoulder switching, camera-aligned shots, timed healing and interactive doors. The target device for tuning is iPhone 14 Pro / Pro Max; real-device frame rate remains unmeasured.

## Reproducible build

Use the `Build and verify Lang Viet v0.6` GitHub Actions workflow on `game-v06-battle-royale`. It uses standard public Linux/macOS runners, verifies the free resource ZIP and the previously tested terrain archive, converts native resources, builds ARM64 and runs balanced and HD simulator checks. Only a successful run publishes an unsigned candidate IPA.

The Node tool versions are locked. The workflow pins the KTX download and resource archives by SHA-256. Required build tools are Node 22, Python 3, FFmpeg, KTX-Software 4.4.2 and Xcode with an iOS simulator. No paid asset API is used.

After downloading and verifying the resource collection described in the workflow:

```sh
npm ci --prefix game_tools
node game_tools/convert_combat.mjs /absolute/path/LangViet-SinhTon-Free-Assets-20261216 /absolute/path/native-art
python3 game_tools/prepare_audio.py /absolute/path/LangViet-SinhTon-Free-Assets-20261216 /absolute/path/native-art
```

Restore the verified `v0.5-ci-assets` archive into the repository, then overlay the contents of `native-art` into `LangViet/Art`. On macOS:

```sh
xcodebuild -project LangViet.xcodeproj -scheme LangViet -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build ARCHS=arm64 CODE_SIGNING_ALLOWED=NO build
LANGVIET_CI_HD=0 bash scripts/smoke_ios.sh
mv smoke smoke-balanced
LANGVIET_CI_HD=1 bash scripts/smoke_ios.sh
```

Simulator checks cover launch, local profile/lobby/queue, data integrity, model/audio loading, door collision, combat regression checks, HUD routing and five seconds in battle. They do not replace physical iPhone testing or a long match playtest. Crouch and prone use explicit visual pose fallbacks, not new motion-capture clips. Cars/aircraft in the separate asset collection are not represented as playable vehicle systems in this build.

See `THIRD_PARTY.md` and the bundled credits. A valid signature is required to install the IPA on an iPhone.
