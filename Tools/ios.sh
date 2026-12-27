#!/usr/bin/env bash
# From a checkout, build the app and run CI. A packaged project needs no downloads.
set -euo pipefail
# The existing imports CI preset includes the learning checks for imported
# cards. The local polish preset needs just the text-import recovery journey.
scope=${ECHO_TEST_SCOPE:-full}
phase=${1:-all}
export LAYOUT=${LAYOUT:-regular}
case "$LAYOUT" in
  regular|compact) ;;
  *) echo "Use LAYOUT=regular or LAYOUT=compact" >&2; exit 2 ;;
esac

# Use the same build-for-testing, audio staging and test-without-building paths
# in an extracted project. Keep repeated runs and the two layouts independent.
packaged=false
out=${2:-build}
if [ "$out" != build ] || { [ ! -e .git ] && [ "${GITHUB_ACTIONS:-}" != true ]; }; then
  packaged=true
fi
if [ "$phase" = offline ] || { [ "$phase" = all ] && [ "$packaged" = true ]; }; then
  mkdir -p build
  out=$(mktemp -d "build/offline-$LAYOUT.XXXXXX")
  echo "Local iOS test output: $out"
  for step in prepare compile test; do bash "$0" "$step" "$out"; done
  exit 0
fi
if [ "$phase" = all ]; then
  for step in prepare compile test release; do bash "$0" "$step"; done
  exit 0
fi
if [ "$phase" = prepare ]; then
  mkdir -p "$out"
  if [ "$packaged" = true ]; then
    for input in EchoMind.xcodeproj/project.pbxproj EchoMind.xcodeproj/xcshareddata/xcschemes/EchoMind.xcscheme \
      Resources/{Starter.json,Learning.json,English.elex,Exam.json,ggml-tiny.en-q5_1.bin} \
      Vendor/whisper.xcframework/{Info.plist,ios-arm64_x86_64-simulator/whisper.framework/whisper} Tools/narration.txt; do
      if [ ! -s "$input" ]; then
        echo "Missing $input. Use the complete extracted project or prepare a source checkout first." >&2
        exit 1
      fi
    done
    echo "Local packaged project (revision not verified)" > "$out/revision.txt"
  else
    python3 Tools/build_lexicon.py | tee build/lexicon.txt
    python3 Tools/prepare_speech.py | tee build/speech.txt
    python3 Server/test_bridge.py
    git rev-parse HEAD > build/revision.txt
    curl --fail --location --silent --show-error --retry 2 --max-time 60 \
      https://github.com/yonaskolb/XcodeGen/releases/download/2.49.1/xcodegen.zip -o build/xcodegen.zip
    echo "85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b  build/xcodegen.zip" | shasum -a 256 -c -
    unzip -oq build/xcodegen.zip -d build
    build/xcodegen/bin/xcodegen generate --spec project.yml
  fi
  xcodebuild -version | tee -a "$out/revision.txt"
  xcrun simctl list devices available --json > "$out/devices.json"
  export SDK_VERSION="$(xcrun --sdk iphonesimulator --show-sdk-version)"
  udid=$(python3 - "$out" <<'PY'
import os,json,sys
from pathlib import Path
out=Path(sys.argv[1])
devices=json.loads((out/'devices.json').read_text())['devices']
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
with (out/'revision.txt').open('a') as file:
    print('Simulator SDK',os.environ['SDK_VERSION'],file=file)
    print(phone['name'],'iOS','.'.join(map(str,runtime)),os.getenv('LAYOUT'),file=file)
print(phone['udid'])
PY
  )
  cat "$out/revision.txt"
  echo "$udid" > "$out/udid"
  xcrun simctl boot "$udid" || xcrun simctl bootstatus "$udid" -b
  exit 0
fi
udid=$(cat "$out/udid")
args=(-project EchoMind.xcodeproj -scheme EchoMind -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$out/DD" CODE_SIGNING_ALLOWED=NO)
if [ "$phase" = compile ]; then
  xcodebuild build-for-testing "${args[@]}" -configuration Debug | tee "$out/compile.log" | grep -E 'warning:|error:|SUCCEEDED|FAILED'
  # Keep both synthetic recordings in Debug products, never Resources or Release.
  products="$out/DD/Build/Products/Debug-iphonesimulator"
  app="$products/EchoMind.app"
  tests=$(find "$products" -name EchoTests.xctest -type d -print -quit)
  if [ ! -d "$app" ] || [ -z "$tests" ]; then
    echo "Missing Debug app or EchoTests.xctest in $products" >&2
    exit 1
  fi
  synthesize() {
    if [ -n "${ECHO_TEST_VOICE:-}" ]; then say -v "$ECHO_TEST_VOICE" "$@"; else say "$@"; fi
  }
  synthesize -r 142 -o "$out/Listening.aiff" \
    "We walked along the river bank before breakfast. I went to the bank to exchange some money. Our plane will take off at noon."
  if [ "$LAYOUT" = regular ]; then
    afconvert -f m4af -d aac "$out/Listening.aiff" "$app/Listening.m4a"
    sample="$app/Listening.m4a"
  else
    cp "$out/Listening.aiff" "$app/Listening.aiff"
    sample="$app/Listening.aiff"
  fi
  synthesize -r 145 -f Tools/narration.txt -o "$tests/Narration.aiff"
  if [ ! -s "$sample" ] || [ ! -s "$tests/Narration.aiff" ]; then
    echo "Audio fixture generation failed. Set ECHO_TEST_VOICE to an installed English voice." >&2
    exit 1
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
  echo 'Preparing test clipboard'
  if ! printf '%s' 'We see the river bank. Planes take off now.' | xcrun simctl pbcopy "$udid"; then
    echo 'Clipboard staging unavailable, the input test can type the same two sentences.'
  fi
  echo 'Starting XCTest'
  if [ "$packaged" = false ] && [ "$LAYOUT" = regular ] && [ "${GITHUB_ACTIONS:-}" = true ] && [ "$scope" = full ]; then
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
    if [ "$scope" = polish ] || [ "$scope" = imports ]; then
      set -- -only-testing:EchoTests/StudyTests -only-testing:EchoTests/ExposureTests \
        -only-testing:EchoTests/TeachingTests -only-testing:EchoTests/SpellingGuideTests \
        -only-testing:EchoTests/ContextFailureTests -only-testing:EchoTests/ImportContextTests \
        -only-testing:EchoUITests/PlanJourney
      if [ "$scope" = imports ]; then
        set -- "$@" -only-testing:EchoUITests/ImportJourney
      else
        set -- "$@" -only-testing:EchoUITests/ImportJourney/testImportText
      fi
    fi
    if [ "$packaged" = true ]; then
      set -- "$@" -skip-testing:EchoTests/CapabilityTests/testPublicDictionaryTransport
    fi
    xcodebuild test-without-building "${args[@]}" "$@" -parallel-testing-enabled NO \
      -resultBundlePath "$out/Tests.xcresult" 2>&1 | tee "$out/tests.log"
  }
  # The simulator is freshly allocated. Its clipboard, fixtures and study data
  # contain only the artificial examples used by the tests. Capture the real UI.
  start_capture() {
    [ "$scope" = full ] || return 0
    [ "$packaged" = false ] && [ "$LAYOUT" = regular ] && [ "${GITHUB_ACTIONS:-}" = true ] || return 0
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
    grep -q 'Timed out waiting for AX loaded notification' "$out/tests.log" || exit 1
    if grep -Eq '(testExampleRound|testFourMeaningsAndReturn|testLearningJourney).*passed' "$out/tests.log"; then exit 1; fi
    mv "$out/tests.log" "$out/ax-initial.log"
    mv "$out/Tests.xcresult" "$out/Initial.xcresult"
    start_capture
    status=0
    run_tests || status=$?
    stop_capture
    [ "$status" -eq 0 ] || exit "$status"
  fi
  if grep -q 'No symbol named' "$out/tests.log"; then exit 1; fi
  if [ "${ECHO_TEST_SCOPE:-full}" = imports ]; then
    for test_name in testImportPhoto testImportText testTwoPersonalMeanings testRecoverPersonalEdit; do
      grep -q "$test_name.*passed" "$out/tests.log" || { echo "No passing result for $test_name" >&2; exit 1; }
    done
    for marker in ORIENTATION EDITOR; do
      grep -q "PROBE $marker" "$out/tests.log" || { echo "Missing PROBE $marker" >&2; exit 1; }
    done
    echo "Import and word picker probes passed"
  fi
  if [ "$scope" = polish ] || [ "$scope" = imports ]; then
    for test_name in testShippedBooksAreUniqueAndResolvable testPracticeExposure testGiveUpAndContinue testDailyStudy testImportText testOnlyAmbiguousBookPromptsHaveAClue; do
      grep -q "$test_name.*passed" "$out/tests.log" || { echo "Missing $test_name" >&2; exit 1; }
    done
    for suite in ExposureTests TeachingTests ContextFailureTests ImportContextTests; do
      grep -q "$suite.*test.*passed" "$out/tests.log" || { echo "Missing $suite" >&2; exit 1; }
    done
    echo "Focused learning and service recovery tests passed"
    exit 0
  fi
  for test_name in testExampleRound testLargerTextAndUndo testBundledReading testFourMeaningsAndReturn \
    testLearningJourney testImportPhoto testImportText testDailyStudy testListenAndReturn testLecturePages \
    testBlankPDFPreservesEditor testInvalidAudioAndSilence testHalfSecondBoundaryUsesTimestampPrecision \
    testGiveUpAndContinue testTwoPersonalMeanings testRecoverPersonalEdit testSpellingPreviewAndRevealFollowThePendingSenseOnly \
    testPracticePagesRespectCurrentPoolAndFormalHistory testSnapshotConflictFailsBeforeReplacingReadableBytes; do
    grep -q "$test_name.*passed" "$out/tests.log" || { echo "No passing result for $test_name" >&2; exit 1; }
  done
  for marker in PATH RELOAD UNDO LOOP WHISPER MEDIA; do
    grep -q "PROBE $marker" "$out/tests.log" || { echo "Missing PROBE $marker" >&2; exit 1; }
  done
elif [ "$phase" = release ]; then
  if [ "$LAYOUT" != regular ]; then exit 0; fi
  xcodebuild build "${args[@]}" -configuration Release ONLY_ACTIVE_ARCH=YES | tee build/release.log | grep -E 'warning:|error:|SUCCEEDED|FAILED'
  ditto -c -k --keepParent build/DD/Build/Products/Release-iphonesimulator/EchoMind.app build/EchoMind-Simulator.zip
else
  echo "Unknown step: $phase" >&2
  exit 2
fi
