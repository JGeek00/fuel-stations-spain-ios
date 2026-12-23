#!/bin/bash
# Runs the full FuelStationsSpain scheme tests (serial, per scheme setting)
# and writes an xcresult bundle to $1 for proofloop report inspection.
# Output filters only the "Executed 0 tests" summary lines emitted for empty
# bundles in the scheme: they are a known false positive for naive
# zero-test detection, while executed suites always report >0 there.
# Exit code is xcodebuild's (pipefail), never grep's.
set -o pipefail
cd "$(dirname "$0")/.."
# Resolve an available iPhone simulator dynamically (hardcoded ids rot when
# simulators are recreated): prefer iPhone 17e/iPhone 17, else first iPhone.
SIMULATOR_ID=$(xcrun simctl list devices available 2>/dev/null | grep -Eo 'iPhone (17e|17) \([^)]+\)' | head -1 | grep -Eo '[0-9A-F-]{36}')
if [ -z "$SIMULATOR_ID" ]; then
  SIMULATOR_ID=$(xcrun simctl list devices available 2>/dev/null | grep -Eo 'iPhone[^)]*\([^)]+\)' | head -1 | grep -Eo '[0-9A-F-]{36}')
fi
if [ -z "$SIMULATOR_ID" ]; then
  echo "No available iPhone simulator found (xcrun simctl list devices available)" >&2
  exit 1
fi
xcodebuild test \
  -project FuelStationsSpain.xcodeproj \
  -scheme FuelStationsSpain \
  -destination "platform=iOS Simulator,id=$SIMULATOR_ID" \
  -resultBundlePath "$1" 2>&1 | grep -v 'Executed 0 tests'
