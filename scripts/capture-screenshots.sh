#!/usr/bin/env bash
#
# Captures seeded, deterministic screenshots of KeepFresh.
#
# Drives the iOS Simulator: builds the app, then launches it once per screen
# with -screenshotMode and grabs a PNG. Two modes:
#
#   readme (default)  One screen in isolation per launch (-screenshotScreen
#                     <name>, see ScreenshotRouter in SceneDelegate.swift).
#                     Home and Items in light and dark. iPhone 16e.
#   store             App Store set: the full demo app (-screenshotScreen demo
#                     -demoScreen <name>, see DemoSupport), light only, on the
#                     6.9" iPhone 17 Pro Max (1320x2868), with a clean status
#                     bar. Frame them with scripts/frame-screenshots.sh.
#
# Usage:  ./scripts/capture-screenshots.sh
#         MODE=store ./scripts/capture-screenshots.sh
#         DEVICE="iPhone 17 Pro" ./scripts/capture-screenshots.sh
# Output: readme → docs/media/screenshots/<screen>-<appearance>.png
#         store  → docs/app-store/screenshots/raw/<NN>-<screen>.png
#
set -euo pipefail

MODE="${MODE:-readme}"
SCHEME="KeepFresh"
BUNDLE_ID="com.maria.keepfresh"
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Outside the repo: ~/Desktop is iCloud-synced, and its extended attributes
# break code signing when build products live inside the project folder.
DERIVED="${TMPDIR:-/tmp}/keepfresh-screenshots-dd"
# Same dates, units and wording on every run, whatever the Mac is set to.
LOCALE_ARGS=(-AppleLanguages "(en)" -AppleLocale en_US)

case "$MODE" in
  readme)
    DEVICE="${DEVICE:-iPhone 16e}"
    OUT_DIR="$PROJECT_DIR/docs/media/screenshots"
    # Screens captured in light only, and the subset also captured in dark.
    LIGHT_SCREENS=(home items addItem itemDetails notifications settings)
    DARK_SCREENS=(home items)
    ;;
  store)
    DEVICE="${DEVICE:-iPhone 17 Pro Max}"
    OUT_DIR="$PROJECT_DIR/docs/app-store/screenshots/raw"
    # Order = order on the store page. Names are DemoSupport's -demoScreen.
    STORE_SCREENS=(home items details calendar insights shopping)
    ;;
  *)
    echo "error: MODE must be readme or store, not '$MODE'" >&2
    exit 1
    ;;
esac

mkdir -p "$OUT_DIR"

# Resolve the device's UDID by name. When several runtimes have a device of
# that name, take the one on the newest iOS.
DEVICE_ID="$(xcrun simctl list devices available -j | python3 -c '
import json, re, sys
name = sys.argv[1]
devices = json.load(sys.stdin)["devices"]
def version(runtime):
    return [int(n) for n in re.findall(r"\d+", runtime.split("iOS-")[-1])]
found = [(version(rt), d["udid"]) for rt, ds in devices.items() if "iOS" in rt
         for d in ds if d["name"] == name]
print(max(found)[1] if found else "")
' "$DEVICE")"
if [[ -z "$DEVICE_ID" ]]; then
  echo "error: no available simulator named '$DEVICE'" >&2
  exit 1
fi

echo "==> Booting $DEVICE ($DEVICE_ID)"
xcrun simctl boot "$DEVICE_ID" 2>/dev/null || true
open -a Simulator
xcrun simctl bootstatus "$DEVICE_ID" -b

echo "==> Building $SCHEME for simulator"
xcodebuild \
  -project "$PROJECT_DIR/KeepFresh.xcodeproj" \
  -scheme "$SCHEME" \
  -sdk iphonesimulator \
  -configuration Debug \
  -derivedDataPath "$DERIVED" \
  -destination "generic/platform=iOS Simulator" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  build >/dev/null

APP_PATH="$DERIVED/Build/Products/Debug-iphonesimulator/$SCHEME.app"
echo "==> Installing $APP_PATH"
xcrun simctl install "$DEVICE_ID" "$APP_PATH"

# Leave the Simulator as we found it, even if a capture fails.
cleanup() {
  xcrun simctl status_bar "$DEVICE_ID" clear 2>/dev/null || true
  xcrun simctl ui "$DEVICE_ID" appearance light 2>/dev/null || true
}
trap cleanup EXIT

# Launches with the given arguments, waits, and saves the screen to $1.
shoot() {
  local out="$1" wait="$2"
  shift 2
  xcrun simctl terminate "$DEVICE_ID" "$BUNDLE_ID" 2>/dev/null || true
  xcrun simctl launch "$DEVICE_ID" "$BUNDLE_ID" -screenshotMode "${LOCALE_ARGS[@]}" "$@" >/dev/null
  sleep "$wait"
  xcrun simctl io "$DEVICE_ID" screenshot "$out" >/dev/null 2>&1
  echo "    saved ${out#"$PROJECT_DIR/"}"
}

if [[ "$MODE" == "readme" ]]; then
  echo "==> Capturing light screens"
  for screen in "${LIGHT_SCREENS[@]}"; do
    xcrun simctl ui "$DEVICE_ID" appearance light
    shoot "$OUT_DIR/${screen}-light.png" 3.5 -screenshotScreen "$screen"
  done

  echo "==> Capturing dark screens"
  for screen in "${DARK_SCREENS[@]}"; do
    xcrun simctl ui "$DEVICE_ID" appearance dark
    shoot "$OUT_DIR/${screen}-dark.png" 3.5 -screenshotScreen "$screen"
  done
else
  echo "==> Capturing the App Store set"
  xcrun simctl ui "$DEVICE_ID" appearance light
  xcrun simctl status_bar "$DEVICE_ID" override --time "9:41" \
    --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 \
    --batteryState charged --batteryLevel 100
  index=1
  for screen in "${STORE_SCREENS[@]}"; do
    # Pushed screens and charts need a moment longer to settle.
    wait=4
    [[ "$screen" == "insights" || "$screen" == "calendar" ]] && wait=5
    shoot "$OUT_DIR/$(printf '%02d' "$index")-${screen}.png" "$wait" \
      -screenshotScreen demo -demoScreen "$screen"
    index=$((index + 1))
  done
fi

echo "==> Done. Screenshots in ${OUT_DIR#"$PROJECT_DIR/"}/"
