#!/usr/bin/env bash
#
# Sets the build number (CURRENT_PROJECT_VERSION) for every configuration of
# every target, so the app and its tests stay in step. App Store Connect
# refuses a build number it has already seen for the same version, so run
# this before each re-upload (Stage 5, T28/T32). agvtool doesn't work here:
# the project has no VERSIONING_SYSTEM.
#
# Usage:  scripts/bump-build.sh        current + 1
#         scripts/bump-build.sh 7      set it to 7 (not lower than today's)
# Then commit: chore: bump build to N
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PBXPROJ="${PBXPROJ:-$PROJECT_DIR/KeepFresh.xcodeproj/project.pbxproj}"

current_values="$(grep -oE 'CURRENT_PROJECT_VERSION = [0-9]+;' "$PBXPROJ" | grep -oE '[0-9]+' | sort -un)"
if [[ -z "$current_values" ]]; then
  echo "No CURRENT_PROJECT_VERSION found in $PBXPROJ" >&2
  exit 1
fi
if [[ "$(wc -l <<<"$current_values" | tr -d ' ')" != 1 ]]; then
  echo "Configurations disagree on the build number ($(echo $current_values)); the highest wins." >&2
fi
current="$(tail -1 <<<"$current_values")"

if [[ $# -eq 0 ]]; then
  new=$((current + 1))
elif [[ "$1" =~ ^[1-9][0-9]*$ ]]; then
  new="$1"
  if (( new < current )); then
    echo "Build $new is lower than the current build $current; App Store Connect needs it to go up." >&2
    exit 1
  fi
else
  echo "Usage: $0 [build number, a whole number ≥ 1]" >&2
  exit 1
fi

sed -i '' -E "s/CURRENT_PROJECT_VERSION = [0-9]+;/CURRENT_PROJECT_VERSION = $new;/" "$PBXPROJ"
count="$(grep -c "CURRENT_PROJECT_VERSION = $new;" "$PBXPROJ")"
echo "Build $current → $new ($count configurations)"
