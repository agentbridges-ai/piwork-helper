#!/bin/sh
set -eu

repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
PIWORK_HELPER_OUTPUT_DIR=${PIWORK_HELPER_OUTPUT_DIR:-"$repo_dir/dist"}
export PIWORK_HELPER_OUTPUT_DIR
PIWORK_HELPER_LOCAL_ARCH_ONLY=1 "$repo_dir/scripts/build-app.sh"
local_arch=$(uname -m)
PIWORK_HELPER_LOCAL_ARCHIVE="$PIWORK_HELPER_OUTPUT_DIR/piwork-helper-${PIWORK_HELPER_VERSION:-0.1.0}-macos-$local_arch.tar.gz" \
  "$repo_dir/install.sh" --local
