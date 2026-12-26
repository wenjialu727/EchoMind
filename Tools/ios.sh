#!/usr/bin/env bash
# Run from the repository root on a standard macOS runner.
set -euo pipefail
mkdir -p build
git rev-parse HEAD > build/revision.txt
xcodebuild -version | tee -a build/revision.txt
curl --fail --location --silent --show-error --retry 2 --max-time 60 \
  https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip -o build/xcodegen.zip
echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  build/xcodegen.zip" | shasum -a 256 -c -
unzip -oq build/xcodegen.zip -d build
build/xcodegen/bin/xcodegen generate --spec project.yml
xcrun simctl list devices available --json > build/devices.json
udid=$(python3 - <<'PY'
import os,json
devices=json.load(open('build/devices.json'))['devices']
phones=[(tuple(int(x) for x in k.split('iOS-')[-1].split('-') if x.isdigit()),d)
        for k,v in devices.items() if 'iOS-' in k for d in v if d['name'].startswith('iPhone')]
def score(pair):
    runtime,d=pair
    name=d['name']
    if os.getenv('LAYOUT')=='compact':
        return ('SE' in name,'mini' in name,'16e' in name,runtime)
    return (name=='iPhone 16 Pro',name=='iPhone 17 Pro',runtime)
runtime,phone=max(phones,key=score)
with open('build/revision.txt','a') as file:
    print(phone['name'],'iOS',runtime,os.getenv('LAYOUT'),file=file)
print(phone['udid'])
PY
)
cat build/revision.txt
xcrun simctl boot "$udid" || xcrun simctl bootstatus "$udid" -b
args=(-project EchoMind.xcodeproj -scheme EchoMind -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO)
xcodebuild build-for-testing "${args[@]}" | tee build/compile.log | grep -E 'warning:|error:|SUCCEEDED|FAILED'
xcrun simctl bootstatus "$udid" -b
if [ "$LAYOUT" = compact ]; then
  xcrun simctl ui "$udid" appearance dark
else
  xcrun simctl ui "$udid" appearance light
fi
xcrun simctl status_bar "$udid" override --time '9:41' --batteryState charged --batteryLevel 100 || true
xcodebuild test-without-building "${args[@]}" -parallel-testing-enabled NO \
  -resultBundlePath build/Tests.xcresult | tee build/tests.log
grep -q 'testBundledReading.*passed' build/tests.log
grep -q 'testFourMeaningsAndReturn.*passed' build/tests.log
if grep -q 'No symbol named' build/tests.log; then exit 1; fi
if [ "$LAYOUT" = regular ]; then
  xcodebuild build "${args[@]}" -configuration Release ONLY_ACTIVE_ARCH=YES | tee build/release.log | grep -E 'warning:|error:|SUCCEEDED|FAILED'
  ditto -c -k --keepParent build/DD/Build/Products/Release-iphonesimulator/EchoMind.app build/EchoMind-Simulator.zip
fi
