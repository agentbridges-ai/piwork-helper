#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
version=${PIWORK_HELPER_VERSION:-0.1.0}
build_number=${PIWORK_HELPER_BUILD_NUMBER:-1}
configuration=${PIWORK_HELPER_CONFIGURATION:-release}
output_dir=${PIWORK_HELPER_OUTPUT_DIR:-"$repo_dir/dist"}
app_dir="$output_dir/Piwork Helper.app"
binary_dir="$app_dir/Contents/MacOS"

if [ "${PIWORK_HELPER_REQUIRE_DISTRIBUTION:-0}" = 1 ]; then
  test -n "${PIWORK_HELPER_CODESIGN_IDENTITY:-}" || {
    printf 'PIWORK_HELPER_CODESIGN_IDENTITY is required for a release build.\n' >&2
    exit 1
  }
  test -n "${PIWORK_HELPER_NOTARY_PROFILE:-}" || {
    printf 'PIWORK_HELPER_NOTARY_PROFILE is required for a release build.\n' >&2
    exit 1
  }
fi

rm -rf "$app_dir"
mkdir -p "$binary_dir"

cd "$repo_dir"
swift build -c "$configuration" --arch arm64 --arch x86_64
binary_root=$(swift build -c "$configuration" --arch arm64 --arch x86_64 --show-bin-path)
binary_path="$binary_root/piwork-helper"
test -x "$binary_path"

cp "$binary_path" "$binary_dir/piwork-helper"
sed \
  -e "s/__PIWORK_HELPER_VERSION__/$version/g" \
  -e "s/__PIWORK_HELPER_BUILD__/$build_number/g" \
  "$repo_dir/Info.plist" > "$app_dir/Contents/Info.plist"

if [ -n "${PIWORK_HELPER_CODESIGN_IDENTITY:-}" ]; then
  codesign --force --options runtime --timestamp \
    --sign "$PIWORK_HELPER_CODESIGN_IDENTITY" "$app_dir"
else
  codesign --force --sign - "$app_dir"
fi
codesign --verify --deep --strict "$app_dir"

archive="$output_dir/piwork-helper-$version-macos-universal.tar.gz"
rm -f "$archive" "$archive.sha256"
tar -C "$output_dir" -czf "$archive" "Piwork Helper.app"
(
  cd "$output_dir"
  shasum -a 256 "$(basename "$archive")" > "$(basename "$archive").sha256"
)

if [ -n "${PIWORK_HELPER_NOTARY_PROFILE:-}" ]; then
  xcrun notarytool submit "$archive" --keychain-profile "$PIWORK_HELPER_NOTARY_PROFILE" --wait
  xcrun stapler staple "$app_dir"
  tar -C "$output_dir" -czf "$archive" "Piwork Helper.app"
  (
    cd "$output_dir"
    shasum -a 256 "$(basename "$archive")" > "$(basename "$archive").sha256"
  )
fi

archive_sha256=$(shasum -a 256 "$archive" | awk '{print $1}')
manifest="$output_dir/piwork-helper-$version-manifest.json"
cat > "$manifest" <<JSON
{
  "version": "$version",
  "protocol": {
    "minimum": 1,
    "maximum": 1
  },
  "platform": {
    "minimumMacOS": "13.0",
    "architectures": ["arm64", "x86_64"]
  },
  "asset": {
    "name": "$(basename "$archive")",
    "sha256": "$archive_sha256"
  }
}
JSON

printf '%s\n' "$archive"
