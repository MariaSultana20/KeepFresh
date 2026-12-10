#!/usr/bin/env bash
# Downloads one Microsoft Fluent Emoji 3D icon per item category into
# Assets.xcassets/Categories (namespaced, so code loads "Categories/Dairy").
# Fluent Emoji is MIT-licensed: https://github.com/microsoft/fluentui-emoji
# Re-run any time the category list in CategoryIcon.swift changes.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="$ROOT/KeepFresh/Resources/Assets.xcassets/Categories"
BASE="https://raw.githubusercontent.com/microsoft/fluentui-emoji/main/assets"

# asset name | Fluent folder name | file stem
ICONS=(
  "Dairy|Glass of milk|glass_of_milk"
  "Bakery|Bread|bread"
  "Beverages|Beverage box|beverage_box"
  "Pantry|Canned food|canned_food"
  "Snacks|Cookie|cookie"
  "Frozen|Ice|ice"
  "MeatSeafood|Cut of meat|cut_of_meat"
  "Cosmetics|Lipstick|lipstick"
  "PersonalCare|Lotion bottle|lotion_bottle"
  "Medicine|Pill|pill"
  "Baby|Baby bottle|baby_bottle"
  "Pet|Paw prints|paw_prints"
  "Household|Sponge|sponge"
  "Other|Package|package"
)

mkdir -p "$DEST"
cat > "$DEST/Contents.json" <<'JSON'
{
  "info" : { "author" : "xcode", "version" : 1 },
  "properties" : { "provides-namespace" : true }
}
JSON

for entry in "${ICONS[@]}"; do
  IFS='|' read -r asset folder stem <<< "$entry"
  set_dir="$DEST/$asset.imageset"
  mkdir -p "$set_dir"
  url="$BASE/${folder// /%20}/3D/${stem}_3d.png"
  curl -fsSL "$url" -o "$set_dir/$asset.png"
  # The 256px source is used as the @3x image (sharp up to ~85pt).
  cat > "$set_dir/Contents.json" <<JSON
{
  "images" : [
    { "filename" : "$asset.png", "idiom" : "universal", "scale" : "3x" }
  ],
  "info" : { "author" : "xcode", "version" : 1 }
}
JSON
  echo "ok  $asset"
done
