#!/bin/bash
# The checks that need no Mac: the app's own analysis code, compiled as a command-line tool.
# Run by .github/workflows/checks.yml on a Linux machine (plentiful) and by build.yml on a Mac
# (often in short supply), from this one list of files, so the two can't drift apart.
# Add a new pure file from SwingLab/Models or SwingLab/Analysis to PURE below.
#
# After a change to what the app says, copy the run-through the real-swing check writes
# ($CHECKS_TMP/now.jsonl.script.md) over Docs/session-script.md, read it, and commit it.
#
# usage: Tools/checks.sh tests            the Swift tests on simulated swings
#        Tools/checks.sh real-swings      the saved tracking of the reference swings, measured again
#        Tools/checks.sh privacy          no network code outside the two allowed files
#        Tools/checks.sh evaluate-tool <where to put it>
#        Tools/checks.sh measure-files    the list of files that turn tracking into measurements
#                                         (Tools/analyze/build.sh builds the video tool from it)
#        Tools/checks.sh bodymodel-tool <where to put it>
#                                         the second 3D body model's sums as a tool
#                                         (.github/workflows/bodymodel.yml, "the app's way")
set -euo pipefail
cd "$(dirname "$0")/.."

# A Mac compiles with Xcode's Swift, anything else with whatever `swiftc` is installed.
if command -v xcrun >/dev/null 2>&1; then SWIFTC="xcrun swiftc"; else SWIFTC="swiftc"; fi
WORK=${CHECKS_TMP:-/tmp/swinglab-checks}
mkdir -p "$WORK"

# What the real-swing check compiles: tracking in, measurements out.
MEASURE="SwingLab/Models/Pose.swift SwingLab/Models/Metrics.swift SwingLab/Models/Reference.swift
  SwingLab/Analysis/SwingAnalyzer.swift SwingLab/Analysis/PersonPicker.swift
  SwingLab/Analysis/LiveFollower.swift SwingLab/Analysis/SwingSpotter.swift
  SwingLab/Models/Focus.swift SwingLab/Models/Miss.swift SwingLab/Models/Session.swift
  SwingLab/Models/SessionScript.swift SwingLab/Models/SetupGuide.swift SwingLab/Models/RangeMinder.swift
  SwingLab/Models/SwingTrace.swift"
# Everything pure, for the tests.
PURE="$MEASURE
  SwingLab/Analysis/SyntheticSwing.swift SwingLab/Analysis/Synthetic3D.swift SwingLab/Analysis/Kinematics.swift SwingLab/Analysis/ImpactSound.swift
  SwingLab/Models/BodyModelMaths.swift
  SwingLab/Models/BallFlight.swift SwingLab/Analysis/BallFinder.swift SwingLab/Analysis/SyntheticBall.swift
  SwingLab/Models/AccessRules.swift SwingLab/Models/LogBuffer.swift
  SwingLab/Models/OverlayGeometry.swift SwingLab/Models/Clubs.swift SwingLab/Models/CourseRound.swift
  SwingLabWatch/WristSwingDetector.swift SwingLabWatch/WatchClubs.swift"

evaluate_tool() {
  $SWIFTC -O -o "$1" $MEASURE Tools/baseline/evaluate/main.swift
}

case "${1:-}" in
  tests)
    $SWIFTC --version 2>&1 | head -1
    $SWIFTC -O -o "$WORK/swingtests" $PURE Tools/swifttest/main.swift
    "$WORK/swingtests"
    ;;

  measure-files)
    echo $MEASURE
    ;;

  evaluate-tool)
    evaluate_tool "${2:?where should the tool go?}"
    ;;

  bodymodel-tool)
    $SWIFTC -O -o "${2:?where should the tool go?}" $MEASURE SwingLab/Analysis/Kinematics.swift \
      SwingLab/Models/BodyModelMaths.swift Tools/bodymodel/applike/main.swift
    ;;

  real-swings)
    # REFSWINGS can point at a folder that already holds poses/ and labels.tsv.
    REF=${REFSWINGS:-}
    if [ -z "$REF" ]; then
      REF="$WORK/refswings"
      rm -rf "$REF"
      git clone -q --depth 1 -b ci-baseline "https://github.com/${GITHUB_REPOSITORY:-andreward35/SwingLab}.git" "$REF"
      tar -xzf "$REF/poses.tar.gz" -C "$REF"
    fi
    evaluate_tool "$WORK/evaluate"
    "$WORK/evaluate" "$REF/poses" "$REF/labels.tsv" "$WORK/now.jsonl"
    python3 Tools/baseline/report.py "$WORK/now.jsonl" > "$WORK/report.txt"
    sed -n 1,45p "$WORK/report.txt"
    # What a session says, written out from the same run (Docs/session-script.md is the copy
    # the owner reads; check.py fails when the two differ).
    echo "session run-through written to $WORK/now.jsonl.script.md"
    python3 Tools/baseline/check.py "$WORK/now.jsonl"
    ;;

  privacy)
    # Two files may talk to the internet, each to one address: the date check, and course
    # mode's questions to GolfKit (off unless the golfer turns it on).
    bad=$(grep -rnE "URLSession|URLRequest|NWConnection|NWPathMonitor|WKWebView|SFSafariViewController|CFSocket|https?://" SwingLab SwingLabWatch --include='*.swift' | grep -v "^SwingLab/App/AccessStore.swift:" | grep -v "^SwingLab/App/CourseService.swift:" || true)
    hosts=$(grep -ohE "https?://[A-Za-z0-9./-]+" SwingLab/App/AccessStore.swift | sort -u)
    course_hosts=$(grep -ohE "https?://[A-Za-z0-9./-]+" SwingLab/App/CourseService.swift | sort -u)
    echo "network code outside AccessStore.swift and CourseService.swift: ${bad:-none}"
    echo "hosts contacted: $hosts $course_hosts"
    # Where the golfer stands must never be sent. The file that talks to GolfKit may not
    # mention a position at all, and the only file that reads the phone's position may not
    # be named anywhere but the course screen.
    leak=$(grep -nEi "latitude|longitude|CLLocation|CoreLocation|coordinate|GeoPoint|position" SwingLab/App/CourseService.swift || true)
    readers=$(grep -rlE "CLLocation|CoreLocation" SwingLab SwingLabWatch --include='*.swift' | sort | tr '\n' ' ')
    users=$(grep -rlE "CourseLocation" SwingLab SwingLabWatch --include='*.swift' | sort | tr '\n' ' ')
    echo "position in the file that talks to GolfKit: ${leak:-none}"
    echo "files that read the phone's position: $readers; files that use it: $users"
    if [ -n "$leak" ] || [ "$course_hosts" != "https://api.golfkit.dev/v1/tools/" ] \
       || [ "$readers" != "SwingLab/App/CourseLocation.swift " ] \
       || [ "$users" != "SwingLab/App/CourseLocation.swift SwingLab/Views/CourseMode.swift " ]; then
      echo "PRIVACY CHECK: FAILED (course mode)"; exit 1
    fi
    # The privacy labels must be files iOS can read.
    python3 -c 'import plistlib, sys
for f in sys.argv[1:]:
    plistlib.load(open(f, "rb")); print(f + ": OK")' SwingLab/PrivacyInfo.xcprivacy SwingLabWatch/PrivacyInfo.xcprivacy
    # Apple refuses an upload that reads certain system values without saying why in the
    # privacy label. Each line: what to look for in the code, then the label entry that covers it.
    undeclared=""
    while read -r line; do
      [ -z "$line" ] && continue
      pattern="${line%% => *}"
      category="${line##* => }"
      for target in SwingLab SwingLabWatch; do
        used=$(grep -rnE "$pattern" "$target" --include='*.swift' | head -3 || true)
        if [ -n "$used" ] && ! grep -q "$category" "$target/PrivacyInfo.xcprivacy"; then
          undeclared="$undeclared
$category is not in $target/PrivacyInfo.xcprivacy but the code uses it:
$used"
        fi
      done
    done <<'LIST'
systemUptime|mach_absolute_time => NSPrivacyAccessedAPICategorySystemBootTime
contentModificationDate|creationDate|modificationDate => NSPrivacyAccessedAPICategoryFileTimestamp
volumeAvailableCapacity|systemFreeSize|systemSize => NSPrivacyAccessedAPICategoryDiskSpace
activeInputModes => NSPrivacyAccessedAPICategoryActiveKeyboards
UserDefaults|AppStorage => NSPrivacyAccessedAPICategoryUserDefaults
LIST
    echo "system values read without a declared reason: ${undeclared:-none}"
    if [ -n "$bad" ] || [ "$hosts" != "https://www.apple.com/" ] || [ -n "$undeclared" ]; then echo "PRIVACY CHECK: FAILED"; exit 1; fi
    echo "PRIVACY CHECK: passed"
    ;;

  *)
    sed -n 2,11p "$0"; exit 2
    ;;
esac
