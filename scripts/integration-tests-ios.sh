#!/bin/bash

set -e # stop script when error occurs
set -u # stop when undefined variable is used
#set -x # print all execution (good for debugging)

# System services the tests do not use
UNUSED_SIMULATOR_SERVICES=(
  # wallpapers and widgets
  com.apple.PosterBoard com.apple.chronod
  # push and background app services
  com.apple.apsd com.apple.amsengagementd com.apple.email.maild com.apple.newsd
  com.apple.calaccessd com.apple.remindd com.apple.homed
  # Siri, suggestions and Spotlight
  com.apple.assistantd com.apple.siriactionsd com.apple.linkd com.apple.suggestd
  com.apple.intelligenceplatformd com.apple.intelligenceflowd com.apple.searchd
  # Health and Fitness
  com.apple.healthd com.apple.healthappd com.apple.fitcore com.apple.nanotimekitcompaniond
  # Photos
  com.apple.assetsd com.apple.photoanalysisd com.apple.mediaanalysisd
)

# A new iOS 27 simulator starts hundreds of processes, which a hosted runner cannot handle.
# The simulator reads the disabled services from this undocumented file when it boots.
disable_unused_simulator_services() {
  store="/private/var/tmp/com.apple.CoreSimulator.SimDevice.$1/disabled.plist"
  mkdir -p "$(dirname "$store")"
  [ -f "$store" ] || plutil -create xml1 "$store"
  for service in "${UNUSED_SIMULATOR_SERVICES[@]}"; do
    /usr/libexec/PlistBuddy -c "Delete :$service" "$store" >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c "Add :$service bool true" "$store"
  done
}

# path to the script folder
SCRIPT_FOLDER=$( cd "$( dirname "${BASH_SOURCE[0]}" )" && pwd )

# Pass --verbose to include SDK and IntegrationHelper HTTP logs.
TEST_LOGGING=false
if [ "$#" -gt 1 ]; then
  echo "Usage: $0 [--verbose]" >&2
  exit 2
fi

case "${1:-}" in
  "") ;;
  --verbose) TEST_LOGGING=true ;;
  *)
    echo "Usage: $0 [--verbose]" >&2
    exit 2
    ;;
esac

# list available iOS Simulators
xcrun simctl list devices available

# get the first available iOS Simulator ID
SIM_ID=$(xcrun simctl list devices available | grep 'iPhone' | head -n 1 | grep -oE '[A-F0-9-]{36}')

pushd "$SCRIPT_FOLDER/../example"

# build before booting the simulator, so they do not compete for the runner
flutter build ios --config-only --no-pub --dart-define=INTEGRATION_TEST_LOGGING="$TEST_LOGGING" integration_test/integration_test.dart
xcodebuild build-for-testing -quiet -workspace ios/Runner.xcworkspace -scheme Runner -destination "platform=iOS Simulator,id=$SIM_ID" -parallel-testing-enabled NO

if [ "${CI:-}" = "true" ]; then
  disable_unused_simulator_services "$SIM_ID"
fi

# boot the simulator and wait until it is ready (the Simulator app is not needed and is not installed on every CI image)
echo "Booting iOS Simulator with ID: $SIM_ID"
xcrun simctl bootstatus "$SIM_ID" -b

xcodebuild test-without-building -workspace ios/Runner.xcworkspace -scheme Runner -destination "platform=iOS Simulator,id=$SIM_ID" -parallel-testing-enabled NO

popd
