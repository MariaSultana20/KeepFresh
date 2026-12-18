#!/usr/bin/env bash
#
# Archives KeepFresh for the App Store, checks it with preflight.sh, then
# exports an .ipa or uploads it to App Store Connect (Stage 5, T28).
#
# Usage:  scripts/archive.sh --unsigned      archive without signing + preflight (works before enrollment)
#         TEAM_ID=ABCDE12345 scripts/archive.sh            signed archive, .ipa in build/export/
#         TEAM_ID=ABCDE12345 scripts/archive.sh --upload   signed archive, uploaded to App Store Connect
# Flags:  --allow-dirty   archive even with uncommitted changes (trial runs only)
#
# Signed archives go to ~/Library/Developer/Xcode/Archives so they show in
# Xcode's Organizer (Validate App, Privacy Report, crashes). Signing uses the
# Apple ID in Xcode ▸ Settings ▸ Accounts. TEAM_ID isn't needed once the
# project has its Team set (T16).
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCHEME="KeepFresh"
# Outside the repo: ~/Desktop's extended attributes break signing inside it (F15).
DERIVED="${TMPDIR:-/tmp}/keepfresh-archive-dd"

unsigned=false
upload=false
allow_dirty=false
for arg in "$@"; do
  case "$arg" in
    --unsigned) unsigned=true ;;
    --upload) upload=true ;;
    --allow-dirty) allow_dirty=true ;;
    *) echo "Unknown option: $arg" >&2; exit 1 ;;
  esac
done
if $unsigned && $upload; then
  echo "--unsigned and --upload don't go together: an upload must be signed." >&2
  exit 1
fi

# --- The tag must describe what was built -----------------------------------
dirty="$(git -C "$PROJECT_DIR" status --porcelain --untracked-files=no | grep -vE ' progress\.md$' || true)"
if [[ -n "$dirty" ]]; then
  if $allow_dirty; then
    echo "Warning: archiving with uncommitted changes:"; echo "$dirty"
  else
    echo "Uncommitted changes (commit them, or pass --allow-dirty for a trial run):" >&2
    echo "$dirty" >&2
    exit 1
  fi
fi
commit="$(git -C "$PROJECT_DIR" rev-parse --short HEAD)"
branch="$(git -C "$PROJECT_DIR" branch --show-current)"
[[ "$branch" == "main" ]] || echo "Note: on branch '$branch', not main."

setting() {
  xcodebuild -project "$PROJECT_DIR/KeepFresh.xcodeproj" -scheme "$SCHEME" \
    -configuration Release -showBuildSettings 2>/dev/null \
    | awk -v key="$1" '$1 == key { print $3; exit }'
}
version="$(setting MARKETING_VERSION)"
build="$(setting CURRENT_PROJECT_VERSION)"
stamp="$(date +%Y-%m-%d)"
name="$SCHEME $version ($build) $(date +%H.%M.%S)"

if $unsigned; then
  ARCHIVE="${TMPDIR:-/tmp}/keepfresh-archives/$name.xcarchive"
else
  ARCHIVE="$HOME/Library/Developer/Xcode/Archives/$stamp/$name.xcarchive"
fi

# --- Archive -----------------------------------------------------------------
sign_args=(-allowProvisioningUpdates)
if $unsigned; then
  sign_args=(CODE_SIGNING_ALLOWED=NO)
elif [[ -n "${TEAM_ID:-}" ]]; then
  sign_args+=(DEVELOPMENT_TEAM="$TEAM_ID")
fi

echo "Archiving $SCHEME $version ($build) from $commit…"
xcodebuild archive \
  -project "$PROJECT_DIR/KeepFresh.xcodeproj" \
  -scheme "$SCHEME" \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath "$DERIVED" \
  -archivePath "$ARCHIVE" \
  "${sign_args[@]}" \
  -quiet
echo "Archive: $ARCHIVE"

# --- Preflight -------------------------------------------------------------------
"$PROJECT_DIR/scripts/preflight.sh" "$ARCHIVE"

if $unsigned; then
  echo
  echo "Unsigned archive built and checked. Nothing exported or uploaded."
  exit 0
fi

# --- Export or upload ------------------------------------------------------------
options="$(mktemp -t keepfresh-export).plist"
cp "$PROJECT_DIR/scripts/ExportOptions.plist" "$options"
if $upload; then
  /usr/libexec/PlistBuddy -c "Set :destination upload" "$options"
fi
if [[ -n "${TEAM_ID:-}" ]]; then
  /usr/libexec/PlistBuddy -c "Add :teamID string $TEAM_ID" "$options"
fi

EXPORT_DIR="$PROJECT_DIR/build/export"
xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$options" \
  -exportPath "$EXPORT_DIR" \
  -allowProvisioningUpdates
rm -f "$options"

echo
if $upload; then
  echo "Uploaded $version ($build). Wait for the \"completed processing\" email, then:"
else
  echo "Exported to $EXPORT_DIR. In Xcode ▸ Organizer, select the archive ▸ Validate App."
  echo "When it's uploaded:"
fi
echo "  git tag -a v$version-build$build $commit -m \"App Store $version ($build)\""
echo "  git push origin v$version-build$build"
