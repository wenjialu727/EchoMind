#!/usr/bin/env bash
# Run from the repository root on a standard macOS runner.
set -euo pipefail
phase=${1:-all}
if [ "$phase" = all ]; then
  for step in prepare compile test release; do bash "$0" "$step"; done
  exit 0
fi
export LAYOUT=${LAYOUT:-regular}
if [ "$phase" = prepare ]; then
  mkdir -p build
  python3 Tools/build_lexicon.py | tee build/lexicon.txt
  python3 Tools/prepare_speech.py | tee build/speech.txt
  python3 Server/test_bridge.py
  git rev-parse HEAD > build/revision.txt
  xcodebuild -version | tee -a build/revision.txt
  curl --fail --location --silent --show-error --retry 2 --max-time 60 \
    https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip -o build/xcodegen.zip
  echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  build/xcodegen.zip" | shasum -a 256 -c -
  unzip -oq build/xcodegen.zip -d build
  build/xcodegen/bin/xcodegen generate --spec project.yml
  xcrun simctl list devices available --json > build/devices.json
  export SDK_VERSION="$(xcrun --sdk iphonesimulator --show-sdk-version)"
  udid=$(python3 - <<'PY'
import os,json
devices=json.load(open('build/devices.json'))['devices']
phones=[(tuple(int(x) for x in k.split('iOS-')[-1].split('-') if x.isdigit()),d)
        for k,v in devices.items() if 'iOS-' in k for d in v if d['name'].startswith('iPhone')]
sdk=tuple(map(int,os.environ['SDK_VERSION'].split('.')))
eligible=[p for p in phones if 17 <= p[0][0] <= sdk[0]]
if not eligible:
    raise SystemExit('No iOS 17+ simulator compatible with SDK '+str(sdk))
def score(pair):
    runtime,d=pair
    name=d['name']
    if os.getenv('LAYOUT')=='compact':
        return ('SE' in name,'mini' in name,'16e' in name,runtime)
    return (name=='iPhone 16 Pro',name=='iPhone 17 Pro',runtime)
runtime,phone=max(eligible,key=score)
with open('build/revision.txt','a') as file:
    print('Simulator SDK',os.environ['SDK_VERSION'],file=file)
    print(phone['name'],'iOS','.'.join(map(str,runtime)),os.getenv('LAYOUT'),file=file)
print(phone['udid'])
PY
  )
  cat build/revision.txt
  echo "$udid" > build/udid
  xcrun simctl boot "$udid" || xcrun simctl bootstatus "$udid" -b
  exit 0
fi
udid=$(cat build/udid)
args=(-project EchoMind.xcodeproj -scheme EchoMind -destination "platform=iOS Simulator,id=$udid" -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO)
if [ "$phase" = compile ]; then
  xcodebuild build-for-testing "${args[@]}" | tee build/compile.log | grep -E 'warning:|error:|SUCCEEDED|FAILED'
  # Synthetic speech for the debug UI journey only. No transcript is passed to the recognizer.
  say -r 142 -o build/Listening.aiff \
    "We walked along the river bank before breakfast. I went to the bank to exchange some money. Our plane will take off at noon."
  app=build/DD/Build/Products/Debug-iphonesimulator/EchoMind.app
  if [ "$LAYOUT" = regular ]; then
    afconvert -f m4af -d aac build/Listening.aiff "$app/Listening.m4a"
  else
    cp build/Listening.aiff "$app/Listening.aiff"
  fi
elif [ "$phase" = test ]; then
  xcrun simctl bootstatus "$udid" -b
  appearance=light
  if [ "$LAYOUT" = compact ]; then appearance=dark; fi
  echo "Selecting appearance: $appearance"
  if ! xcrun simctl ui "$udid" appearance "$appearance"; then
    xcrun simctl bootstatus "$udid" -b
    xcrun simctl ui "$udid" appearance "$appearance"
  fi
  echo 'Setting screenshot clock'
  xcrun simctl status_bar "$udid" override --time '9:41' --batteryState charged --batteryLevel 100 || true
  # The synthetic speech is only staged into the UI host's test bundle, never the app target.
  tests=$(find build/DD/Build/Products/Debug-iphonesimulator -name EchoTests.xctest -type d -print -quit)
  if [ -n "$tests" ]; then
    say -r 145 -f Tools/narration.txt -o "$tests/Narration.aiff" || echo "Speech synthesis unavailable"
  fi
  echo 'Preparing test clipboard'
  if ! printf '%s' 'We see the river bank. Planes take off now.' | xcrun simctl pbcopy "$udid"; then
    echo 'Clipboard staging unavailable, the input test can type the same two sentences.'
  fi
  echo 'Starting XCTest'
  if [ "$LAYOUT" = regular ] && [ "${GITHUB_ACTIONS:-}" = true ]; then
    if ! bash Tools/simulator_model.sh; then
      echo 'PROBE LOCAL MODEL unavailable; the UI will check offline handling.'
    fi
    stop_model() {
      for name in bridge model; do
        if [ -f "build/$name.pid" ]; then kill "$(cat "build/$name.pid")" 2>/dev/null || true; fi
      done
    }
    trap stop_model EXIT
  fi
  run_tests() {
    xcodebuild test-without-building "${args[@]}" -parallel-testing-enabled NO \
      -resultBundlePath build/Tests.xcresult 2>&1 | tee build/tests.log
  }
  # The simulator is freshly allocated. Its clipboard, fixtures and study data
  # contain only the artificial examples used by the tests. Capture the real UI.
  start_capture() {
    [ "$LAYOUT" = regular ] && [ "${GITHUB_ACTIONS:-}" = true ] || return 0
    python3 -c 'import time; print("start", time.time())' > build/recording.txt
    xcrun simctl io "$udid" recordVideo --codec=h264 --force "$PWD/build/operations.mov" \
      >> build/recording.txt 2>&1 &
    recording_pid=$!
  }
  stop_capture() {
    if [ -n "${recording_pid:-}" ]; then
      kill -INT "$recording_pid" 2>/dev/null || true
      for _ in {1..35}; do
        kill -0 "$recording_pid" 2>/dev/null || break
        sleep 1
      done
      kill -TERM "$recording_pid" 2>/dev/null || true
      wait "$recording_pid" || true
      python3 -c 'import time; print("stop", time.time())' >> build/recording.txt
      recording_pid=''
    fi
  }
  start_capture
  status=0
  run_tests || status=$?
  stop_capture
  if [ "$status" -ne 0 ]; then
    # Retry once only if the accessibility daemon failed before UI assertions.
    grep -q 'Timed out waiting for AX loaded notification' build/tests.log || exit 1
    if grep -Eq '(testExampleRound|testFourMeaningsAndReturn|testLearningJourney).*passed' build/tests.log; then exit 1; fi
    mv build/tests.log build/ax-initial.log
    mv build/Tests.xcresult build/Initial.xcresult
    start_capture
    status=0
    run_tests || status=$?
    stop_capture
    [ "$status" -eq 0 ] || exit "$status"
  fi
  grep -q 'testExampleRound.*passed' build/tests.log
  grep -q 'testLargerTextAndUndo.*passed' build/tests.log
  grep -q 'PROBE PATH' build/tests.log
  grep -q 'PROBE RELOAD' build/tests.log
  grep -q 'PROBE UNDO' build/tests.log
  grep -q 'PROBE LOOP' build/tests.log
  grep -q 'testBundledReading.*passed' build/tests.log
  grep -q 'testFourMeaningsAndReturn.*passed' build/tests.log
  grep -q 'testLearningJourney.*passed' build/tests.log
  grep -q 'testImportPhoto.*passed' build/tests.log
  grep -q 'testImportText.*passed' build/tests.log
  grep -q 'testDailyStudy.*passed' build/tests.log
  grep -q 'testListenAndReturn.*passed' build/tests.log
  grep -q 'testLecturePages.*passed' build/tests.log
  if grep -q 'No symbol named' build/tests.log; then exit 1; fi
elif [ "$phase" = release ]; then
  if [ "$LAYOUT" != regular ]; then exit 0; fi
  xcodebuild build "${args[@]}" -configuration Release ONLY_ACTIVE_ARCH=YES | tee build/release.log | grep -E 'warning:|error:|SUCCEEDED|FAILED'
  ditto -c -k --keepParent build/DD/Build/Products/Release-iphonesimulator/EchoMind.app build/EchoMind-Simulator.zip
else
  echo "Unknown step: $phase" >&2
  exit 2
fi
