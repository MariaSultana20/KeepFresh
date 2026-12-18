#!/usr/bin/env bash
#
# Checks a Release build of KeepFresh for problems that would bounce the
# App Store upload or get the app rejected (Stage 5, T28). Xcode's Validate
# App covers signing and profiles; this covers what's ours: Info.plist,
# bundle contents, the privacy manifest, the icon and AppConfig.
#
# Usage:  scripts/preflight.sh                       build Release (unsigned) and check it
#         scripts/preflight.sh path/KeepFresh.xcarchive
#         scripts/preflight.sh path/KeepFresh.app
# Exit:   0 = no failures (warnings allowed), 1 = at least one failure.
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUNDLE_ID="com.maria.keepfresh"
SCHEME="KeepFresh"
# Outside the repo: ~/Desktop's extended attributes break builds inside it (F15).
DERIVED="${TMPDIR:-/tmp}/keepfresh-preflight-dd"
ICON_SOURCE="$PROJECT_DIR/KeepFresh/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png"
APP_CONFIG="${APP_CONFIG:-$PROJECT_DIR/KeepFresh/App/AppConfig.swift}"

failures=0
warnings=0
if [[ -t 1 ]]; then red=$'\033[31m'; green=$'\033[32m'; yellow=$'\033[33m'; off=$'\033[0m'
else red=""; green=""; yellow=""; off=""; fi
pass() { printf '  %s✓%s %s\n' "$green" "$off" "$1"; }
fail() { printf '  %s✗%s %s\n' "$red" "$off" "$1"; failures=$((failures + 1)); }
warn() { printf '  %s!%s %s\n' "$yellow" "$off" "$1"; warnings=$((warnings + 1)); }

# --- Find or build the .app -------------------------------------------------
target="${1:-}"
if [[ -z "$target" ]]; then
  echo "Building $SCHEME (Release, generic iOS, unsigned)…"
  xcodebuild build \
    -project "$PROJECT_DIR/KeepFresh.xcodeproj" \
    -scheme "$SCHEME" \
    -configuration Release \
    -destination 'generic/platform=iOS' \
    -derivedDataPath "$DERIVED" \
    CODE_SIGNING_ALLOWED=NO \
    -quiet
  APP="$DERIVED/Build/Products/Release-iphoneos/$SCHEME.app"
elif [[ "$target" == *.xcarchive ]]; then
  APP="$target/Products/Applications/$SCHEME.app"
else
  APP="$target"
fi
[[ -d "$APP" ]] || { echo "No app bundle at $APP" >&2; exit 1; }
PLIST="$APP/Info.plist"
echo "Checking $APP"

plist_get() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true; }

# --- Info.plist --------------------------------------------------------------
echo "Info.plist"
bundle_id="$(plist_get CFBundleIdentifier)"
[[ "$bundle_id" == "$BUNDLE_ID" ]] \
  && pass "Bundle ID is $BUNDLE_ID" \
  || fail "Bundle ID is '$bundle_id', expected $BUNDLE_ID"

version="$(plist_get CFBundleShortVersionString)"
build="$(plist_get CFBundleVersion)"
[[ "$version" =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] \
  && pass "Version $version" \
  || fail "Version '$version' isn't like 1.0 or 1.0.1"
[[ "$build" =~ ^[0-9]+$ ]] \
  && pass "Build $build" \
  || fail "Build '$build' isn't a whole number"

if plutil -convert xml1 -o - "$PLIST" | grep -q '\$('; then
  fail "Info.plist has an unexpanded \$(…) variable"
else
  pass "No unexpanded build variables"
fi

[[ "$(plist_get ITSAppUsesNonExemptEncryption)" == "false" ]] \
  && pass "ITSAppUsesNonExemptEncryption = NO (no compliance question per build)" \
  || fail "ITSAppUsesNonExemptEncryption isn't NO"

camera="$(plist_get NSCameraUsageDescription)"
[[ -n "${camera// /}" ]] \
  && pass "Camera usage description present" \
  || fail "NSCameraUsageDescription missing or empty (ITMS-90683)"

[[ "$(plist_get NSAppTransportSecurity:NSAllowsArbitraryLoads)" == "true" ]] \
  && fail "NSAllowsArbitraryLoads is on" \
  || pass "No App Transport Security exception"

# --- Bundle contents -----------------------------------------------------------
echo "Bundle"
[[ -f "$APP/PrivacyInfo.xcprivacy" ]] \
  && pass "PrivacyInfo.xcprivacy is in the bundle" \
  || fail "PrivacyInfo.xcprivacy is missing from the bundle"

if [[ -n "$(find "$APP" -name 'GoogleService-Info.plist' -print -quit)" ]]; then
  fail "GoogleService-Info.plist is in the bundle (live key, not used in 1.0)"
else
  pass "No GoogleService-Info.plist"
fi

stray_docs="$(find "$APP" -name '*.md' | sed "s|$APP/||" | tr '\n' ' ')"
[[ -z "$stray_docs" ]] \
  && pass "No markdown files bundled" \
  || fail "Markdown files bundled: $stray_docs"

sdk_frameworks=""
if [[ -d "$APP/Frameworks" ]]; then
  sdk_frameworks="$(ls "$APP/Frameworks" | grep -iE 'firebase|google' | tr '\n' ' ' || true)"
fi
[[ -z "$sdk_frameworks" ]] \
  && pass "No Firebase or Google frameworks" \
  || fail "Third-party frameworks 1.0 shouldn't ship: $sdk_frameworks"

binary="$APP/$(plist_get CFBundleExecutable)"
if [[ -f "$binary" ]]; then
  placeholders="$(strings -a "$binary" | grep -E '(^|[^A-Za-z])(TODO|FIXME)([^A-Za-z]|$)|[Ll]orem ipsum' | head -5 || true)"
  [[ -z "$placeholders" ]] \
    && pass "No placeholder text in the binary" \
    || warn "Possible placeholder text in the binary (check it isn't on screen): $(echo "$placeholders" | tr '\n' '|')"
fi

# --- Icon ---------------------------------------------------------------------
echo "Icon"
if [[ -f "$ICON_SOURCE" ]] && sips -g hasAlpha "$ICON_SOURCE" | grep -q 'hasAlpha: no'; then
  pass "1024 icon has no alpha channel"
else
  fail "1024 icon is missing or has an alpha channel (ITMS-90717)"
fi

# --- AppConfig (T7) ------------------------------------------------------------
echo "AppConfig"
current_block="$(sed -n '/static let current/,/^ *)$/p' "$APP_CONFIG")"
for key in privacyPolicyURL supportEmail; do
  if grep -qE "$key: *nil" <<<"$current_block"; then
    fail "AppConfig.$key is nil (T7): About hides it, and review expects it"
  else
    pass "AppConfig.$key is set"
  fi
done
grep -qE "appStoreID: *nil" <<<"$current_block" \
  && warn "AppConfig.appStoreID is nil (expected for 1.0; set it after T22 for Rate KeepFresh)" \
  || pass "AppConfig.appStoreID is set"

# --- Build number not already shipped ----------------------------------------------
echo "Git"
if git -C "$PROJECT_DIR" rev-parse -q --verify "refs/tags/v$version-build$build" >/dev/null; then
  warn "Tag v$version-build$build already exists: App Store Connect refuses a reused build number (run scripts/bump-build.sh)"
else
  pass "Build $build of $version not tagged yet"
fi

echo
if (( failures > 0 )); then
  printf '%s%d failure(s)%s, %d warning(s)\n' "$red" "$failures" "$off" "$warnings"
  exit 1
fi
printf '%sPreflight passed%s, %d warning(s)\n' "$green" "$off" "$warnings"
