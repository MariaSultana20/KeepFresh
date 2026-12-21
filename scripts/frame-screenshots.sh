#!/usr/bin/env bash
#
# Frames the raw App Store screenshots: brand-green background, a caption
# on top, the screenshot below with rounded corners. Output is exactly what
# App Store Connect takes for the 6.9" iPhone: 1320x2868 PNG, sRGB, no alpha.
#
# Run after:  MODE=store ./scripts/capture-screenshots.sh
# Usage:      ./scripts/frame-screenshots.sh
# Input:      docs/app-store/screenshots/raw/<NN>-<screen>.png
# Output:     docs/app-store/screenshots/<NN>-<screen>.png
# Needs:      ImageMagick 7 (brew install imagemagick)
#
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RAW_DIR="$PROJECT_DIR/docs/app-store/screenshots/raw"
OUT_DIR="$PROJECT_DIR/docs/app-store/screenshots"
FONT="${FONT:-/System/Library/Fonts/SFNS.ttf}"

# Canvas and layout (pixels). The screenshot is 78% of the width so the
# caption has room above it and the frame shows below.
WIDTH=1320
HEIGHT=2868
BACKGROUND="#16A34A"   # AppTheme's brand green
SHOT_WIDTH=1030
SHOT_TOP=500
CORNER=64
CAPTION_SIZE=100
# SFNS.ttf is a variable font ImageMagick draws at regular weight; a thin
# white stroke brings it to about semibold.
CAPTION_STROKE=3

# One caption per screen, broken into two even lines (\n). Each must be
# true of what its screenshot shows.
caption_for() {
  case "$1" in
    home)     echo 'Know what expires\nthis week' ;;
    items)    echo 'Everything in your\nkitchen, sorted' ;;
    details)  echo 'Every detail\nat a glance' ;;
    calendar) echo 'Every expiry\ndate ahead' ;;
    insights) echo 'See how much\nyou save' ;;
    shopping) echo 'Restock what\nyou used up' ;;
    *)        return 1 ;;
  esac
}

command -v magick >/dev/null || { echo "error: ImageMagick 7 (magick) not found" >&2; exit 1; }
[[ -f "$FONT" ]] || { echo "error: font not found: $FONT" >&2; exit 1; }
shopt -s nullglob
raws=("$RAW_DIR"/[0-9][0-9]-*.png)
(( ${#raws[@]} )) || { echo "error: no raw screenshots in ${RAW_DIR#"$PROJECT_DIR/"}; run MODE=store ./scripts/capture-screenshots.sh" >&2; exit 1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

for raw in "${raws[@]}"; do
  name="$(basename "$raw" .png)"   # e.g. 01-home
  screen="${name#*-}"              # e.g. home
  caption="$(caption_for "$screen")" || { echo "error: no caption for '$screen'" >&2; exit 1; }
  out="$OUT_DIR/$name.png"

  # Screenshot scaled down, with rounded corners cut by a mask.
  magick "$raw" -alpha off -resize "${SHOT_WIDTH}x" "$work/shot.png"
  shot_height="$(magick identify -format '%h' "$work/shot.png")"
  magick -size "${SHOT_WIDTH}x${shot_height}" xc:black -fill white \
    -draw "roundrectangle 0,0 $((SHOT_WIDTH - 1)),$((shot_height - 1)) $CORNER,$CORNER" \
    "$work/mask.png"
  magick "$work/shot.png" "$work/mask.png" -alpha off -compose CopyOpacity -composite "$work/rounded.png"

  # Caption, centred in the space above the screenshot.
  magick -background none -fill white -stroke white -strokewidth "$CAPTION_STROKE" \
    -font "$FONT" -pointsize "$CAPTION_SIZE" -interline-spacing 6 -gravity center \
    label:"$caption" "$work/caption.png"
  caption_width="$(magick identify -format '%w' "$work/caption.png")"
  (( caption_width <= WIDTH - 120 )) || { echo "error: caption for '$screen' is too wide" >&2; exit 1; }
  caption_height="$(magick identify -format '%h' "$work/caption.png")"
  caption_top=$(( (SHOT_TOP - caption_height) / 2 + 20 ))

  magick -size "${WIDTH}x${HEIGHT}" "xc:$BACKGROUND" \
    "$work/caption.png" -gravity north -geometry "+0+$caption_top" -composite \
    "$work/rounded.png" -gravity north -geometry "+0+$SHOT_TOP" -composite \
    -alpha off -colorspace sRGB -strip "PNG24:$out"

  # App Store Connect rejects anything else.
  read -r w h <<<"$(magick identify -format '%w %h' "$out")"
  alpha="$(sips -g hasAlpha "$out" | awk '/hasAlpha/ {print $2}')"
  if [[ "$w" != "$WIDTH" || "$h" != "$HEIGHT" || "$alpha" != "no" ]]; then
    echo "error: $name is ${w}x${h}, alpha $alpha (want ${WIDTH}x${HEIGHT}, no alpha)" >&2
    exit 1
  fi
  echo "    framed ${out#"$PROJECT_DIR/"}  \"${caption//\\n/ }\""
done

echo "==> Done. ${#raws[@]} screenshots in ${OUT_DIR#"$PROJECT_DIR/"}/"
