#!/bin/sh
# Finds out on a Mac whether the program that AI apps start works, without the sandbox and with it. It
# builds only that program, both ways, into a folder that it removes, and asks a stand-in for the app:
#
#     sh tool/mac_mcp_trial.sh ["Apple Development: …"]
#
# With no identity it signs for this Mac only. The sandbox makes a folder in ~/Library/Containers.
set -eu

cd "$(dirname "$0")/.."
flutter=$(command -v flutter) || { echo "There is no flutter in the PATH."; exit 1; }
FLUTTER_ROOT=${FLUTTER_ROOT:-$("$flutter" --version --machine | sed -n 's/.*"flutterRoot": *"\([^"]*\)".*/\1/p')}
dart="$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart"
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
failed=0

(cd .. && "$flutter" pub get > /dev/null)

ask() { (cd ../packages/agents && "$dart" run tool/try_program.dart "$@"); }

for sandbox in NO YES; do
  echo
  echo "== In a sandbox of its own: $sandbox"
  (
    export FLUTTER_ROOT PROJECT_DIR="$PWD/macos" TARGET_BUILD_DIR="$made/$sandbox"
    export CONTENTS_FOLDER_PATH=Trial.app/Contents PRODUCT_BUNDLE_IDENTIFIER=com.roman10.pursefolk.trial
    export MACOSX_DEPLOYMENT_TARGET=12.0 PURSEFOLK_MCP_SANDBOX="$sandbox"
    ARCHS=$(uname -m) EXPANDED_CODE_SIGN_IDENTITY="${1:--}" sh tool/mac_mcp.sh
  )
  program="$made/$sandbox/Trial.app/Contents/Helpers/pursefolk-mcp"
  codesign --verify --strict "$program" || failed=1
  codesign --display --entitlements - "$program" 2> /dev/null || true
  ask "$program" || failed=1
done

echo
echo "== As above, started by a program that is in a sandbox itself"
echo "It may fail. Then AI apps that are in a sandbox can't start the App Store's Pursefolk."
ask /usr/bin/sandbox-exec -p '(version 1)(allow default)' "$program" || true

echo
if [ "$failed" = 0 ]; then echo "Both ways work."; else echo "Something above doesn't work."; fi
exit "$failed"
