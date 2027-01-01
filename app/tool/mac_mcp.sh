#!/bin/sh
# Xcode runs this when it builds the app for the Mac. It puts the program that AI apps start into
# `Contents/Helpers`: see `packages/agents/README.md`, which also says what nobody has tried yet.
#
# With the build setting PURSEFOLK_MCP_SANDBOX=YES the program is in a sandbox of its own, as the App
# Store wants. It is in a small bundle then, and a link to it is where AI apps look for it.
#
# It comes before Xcode signs the app, because the signature of the app covers that of the program.
set -eu

helpers="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers"
known="$helpers/pursefolk-mcp" bundle="$helpers/pursefolk-mcp.app"
identifier="$PRODUCT_BUNDLE_IDENTIFIER.mcp"
mkdir -p "$helpers"
# The build before may have made the other kind, and the compiler would write through the link.
rm -rf "$known" "$bundle"

if [ "${PURSEFOLK_MCP_SANDBOX:-NO}" = YES ]; then
  signed="$bundle" program="$bundle/Contents/MacOS/pursefolk-mcp"
  mkdir -p "$bundle/Contents/MacOS"
  # Without a name in an Info.plist, macOS makes no sandbox for a program, and stops it.
  cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>pursefolk-mcp</string>
	<key>CFBundleIdentifier</key>
	<string>$identifier</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>pursefolk-mcp</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>${FLUTTER_BUILD_NAME:-1.0.0}</string>
	<key>CFBundleVersion</key>
	<string>${FLUTTER_BUILD_NUMBER:-1}</string>
	<key>LSMinimumSystemVersion</key>
	<string>$MACOSX_DEPLOYMENT_TARGET</string>
	<key>LSUIElement</key>
	<true/>
</dict>
</plist>
PLIST
  ln -s pursefolk-mcp.app/Contents/MacOS/pursefolk-mcp "$known"
else
  signed="$known" program="$known"
fi

cd "$PROJECT_DIR/../../packages/agents"
"$FLUTTER_ROOT/bin/cache/dart-sdk/bin/dart" compile exe --verbosity warning \
  -o "$program" bin/pursefolk_mcp.dart

# Dart compiles only for the processor of this Mac, and two of these programs can't be made into one.
built=$(lipo -archs "$program")
for arch in $ARCHS; do
  if [ "$arch" != "$built" ]; then
    echo "warning: pursefolk-mcp is only for $built, so AI apps can't use Pursefolk on a Mac with $arch."
  fi
done

if [ "${CODE_SIGNING_ALLOWED:-YES}" = YES ]; then
  entitlements="$PROJECT_DIR/Runner/McpDownload.entitlements"
  if [ "$signed" = "$bundle" ]; then entitlements="$PROJECT_DIR/Runner/Mcp.entitlements"; fi
  set -- --force --options runtime --identifier "$identifier" --entitlements "$entitlements"
  # shellcheck disable=SC2086 # These are several.
  codesign "$@" ${OTHER_CODE_SIGN_FLAGS:-} --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$signed"
fi
