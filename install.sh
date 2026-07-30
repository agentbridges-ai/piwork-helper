#!/bin/sh
set -eu

repository=${PIWORK_HELPER_REPOSITORY:-agentbridges-ai/piwork-helper}
label=ai.agentbridges.piwork-helper
app_name="Piwork Helper.app"
install_root="$HOME/Applications"
app_path="$install_root/$app_name"
plist_dir="$HOME/Library/LaunchAgents"
plist_path="$plist_dir/$label.plist"
state_root="$HOME/.piwork/helper"
run_root="$HOME/.piwork/run"
log_root="$HOME/.piwork/logs"
socket_path="$run_root/native-helper.sock"
staging_root="$state_root/staging"
mode=install

version_is_newer() {
  awk -v left="$1" -v right="$2" '
    BEGIN {
      split(left, l, ".");
      split(right, r, ".");
      for (i = 1; i <= 3; i++) {
        if ((l[i] + 0) > (r[i] + 0)) exit 0;
        if ((l[i] + 0) < (r[i] + 0)) exit 1;
      }
      exit 1;
    }
  '
}

for argument in "$@"; do
  case "$argument" in
    --upgrade) mode=upgrade ;;
    --uninstall) mode=uninstall ;;
    --local) mode=local ;;
    *)
      printf 'Unknown option: %s\n' "$argument" >&2
      exit 2
      ;;
  esac
done

uid=$(id -u)
launch_domain="gui/$uid"
launch_target="$launch_domain/$label"

stop_helper() {
  launchctl bootout "$launch_target" >/dev/null 2>&1 || true
  rm -f "$socket_path"
}

if [ "$mode" = uninstall ]; then
  stop_helper
  rm -f "$plist_path"
  rm -rf "$app_path"
  printf 'Piwork Helper was removed. Logs and helper state were preserved in ~/.piwork.\n'
  exit 0
fi

tmp_root=$(mktemp -d "${TMPDIR:-/tmp}/piwork-helper-install.XXXXXX")
cleanup() {
  rm -rf "$tmp_root"
}
trap cleanup EXIT HUP INT TERM

if [ "$mode" = local ]; then
  archive=${PIWORK_HELPER_LOCAL_ARCHIVE:-}
  test -n "$archive" && test -f "$archive"
else
  latest_json="$tmp_root/latest.json"
  curl -fsSL "https://api.github.com/repos/$repository/releases/latest" -o "$latest_json"
  version=$(
    sed -n 's/.*"tag_name":[[:space:]]*"v\{0,1\}\([^"]*\)".*/\1/p' "$latest_json" |
      head -n 1
  )
  test -n "$version"
  asset="piwork-helper-$version-macos-universal.tar.gz"
  base_url="https://github.com/$repository/releases/download/v$version"
  archive="$tmp_root/$asset"
  checksum="$archive.sha256"
  curl -fsSL "$base_url/$asset" -o "$archive"
  curl -fsSL "$base_url/$asset.sha256" -o "$checksum"
  expected_sha256=$(awk -v asset="$asset" '$2 == asset { print $1 }' "$checksum")
  case "$expected_sha256" in
    [0-9a-fA-F][0-9a-fA-F]*) ;;
    *) printf 'Release checksum manifest is invalid.\n' >&2; exit 1 ;;
  esac
  test "${#expected_sha256}" -eq 64
  actual_sha256=$(shasum -a 256 "$archive" | awk '{print $1}')
  test "$actual_sha256" = "$expected_sha256" || {
    printf 'Release archive checksum verification failed.\n' >&2
    exit 1
  }
fi

if tar -tzf "$archive" | grep -Eq '(^/|(^|/)\.\.(/|$))'; then
  printf 'Release archive contains an unsafe path.\n' >&2
  exit 1
fi
tar -xzf "$archive" -C "$tmp_root"
test -x "$tmp_root/$app_name/Contents/MacOS/piwork-helper"
codesign --verify --deep --strict "$tmp_root/$app_name"
if [ "$mode" != local ]; then
  spctl --assess --type execute --verbose "$tmp_root/$app_name"
fi
new_version=$("$tmp_root/$app_name/Contents/MacOS/piwork-helper" --version)
case "$new_version" in
  *[!0-9.]* | "" | .* | *.) printf 'Release has an invalid version.\n' >&2; exit 1 ;;
esac

if [ -x "$app_path/Contents/MacOS/piwork-helper" ]; then
  current_version=$("$app_path/Contents/MacOS/piwork-helper" --version)
  if version_is_newer "$current_version" "$new_version"; then
    printf 'Refusing to downgrade Piwork Helper from %s to %s.\n' \
      "$current_version" "$new_version" >&2
    exit 1
  fi
  if [ "$mode" = upgrade ] && [ "$current_version" = "$new_version" ]; then
    printf 'Piwork Helper %s is already current.\n' "$current_version"
    exit 0
  fi
fi

mkdir -p "$install_root" "$plist_dir" "$state_root" "$run_root" "$log_root" "$staging_root"
chmod 700 "$state_root" "$run_root" "$staging_root"
stop_helper
rm -rf "$app_path"
mv "$tmp_root/$app_name" "$app_path"

cat > "$plist_path" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$label</string>
  <key>ProgramArguments</key>
  <array>
    <string>$app_path/Contents/MacOS/piwork-helper</string>
    <string>--daemon</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>LimitLoadToSessionType</key>
  <string>Aqua</string>
  <key>ProcessType</key>
  <string>Interactive</string>
  <key>StandardOutPath</key>
  <string>$log_root/native-helper.log</string>
  <key>StandardErrorPath</key>
  <string>$log_root/native-helper.error.log</string>
  <key>EnvironmentVariables</key>
  <dict>
    <key>PIWORK_HELPER_SOCKET</key>
    <string>$socket_path</string>
    <key>PIWORK_HELPER_STAGING_ROOT</key>
    <string>$staging_root</string>
  </dict>
  <key>ThrottleInterval</key>
  <integer>5</integer>
</dict>
</plist>
PLIST
chmod 600 "$plist_path"
plutil -lint "$plist_path" >/dev/null
launchctl bootstrap "$launch_domain" "$plist_path"
launchctl kickstart -k "$launch_target"

installed_version=$("$app_path/Contents/MacOS/piwork-helper" --version)
printf 'Piwork Helper %s is installed and running.\n' "$installed_version"
