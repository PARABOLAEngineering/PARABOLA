#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_LOGO="$ROOT_DIR/logo.png"
FLUTTER_DIR="$ROOT_DIR/flutter_ui"
RES_DIR="$FLUTTER_DIR/android/app/src/main/res"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if [ ! -f "$SRC_LOGO" ]; then
  echo "ERROR: Master logo not found at $SRC_LOGO" >&2
  exit 1
fi

BG_HEX="#060A10"

# 1. Extract the pure interior artwork inside the dark squircle (zero #F8F7F7 outer pixels)
#    and create a seamless 1024x1024 obsidian full-bleed master + safe-zone transparent foreground.
magick "$SRC_LOGO" -alpha off -crop 650x650+189+192 +repage \
  -resize 820x820 "$TMP_DIR/art_core.png"

# Radial vignette alpha mask so art_core melts invisibly into #060A10 / transparency
magick -size 820x820 xc:black -fill white \
  -draw "roundrectangle 44,44 776,776 160,160" \
  -blur 0x26 "$TMP_DIR/art_mask.png"

magick "$TMP_DIR/art_core.png" "$TMP_DIR/art_mask.png" -alpha off -compose CopyOpacity -composite \
  "$TMP_DIR/art_feathered.png"

# Full-bleed 1024x1024 opaque master (art centered on #060A10)
magick -size 1024x1024 xc:"$BG_HEX" \
  "$TMP_DIR/art_feathered.png" -gravity center -compose Over -composite \
  -alpha off "$TMP_DIR/master_fullbleed.png"

# Rounded squircle RGBA master (1024x1024) for desktop & legacy launcher icons
magick -size 1024x1024 xc:none -fill white \
  -draw "roundrectangle 0,0 1023,1023 224,224" \
  "$TMP_DIR/squircle_mask.png"

magick "$TMP_DIR/master_fullbleed.png" "$TMP_DIR/squircle_mask.png" \
  -alpha off -compose CopyOpacity -composite \
  "$TMP_DIR/master_squircle.png"

# Circular RGBA master (1024x1024) for Android legacy round icons
magick -size 1024x1024 xc:none -fill white \
  -draw "circle 511.5,511.5 511.5,0" \
  "$TMP_DIR/circle_mask.png"

magick "$TMP_DIR/master_fullbleed.png" "$TMP_DIR/circle_mask.png" \
  -alpha off -compose CopyOpacity -composite \
  "$TMP_DIR/master_round.png"

# Adaptive foreground (1024x1024): scale artwork cleanly inside 66/108 (~61%) Android safe zone
magick -size 1024x1024 xc:none \
  \( "$TMP_DIR/art_feathered.png" -resize 700x700 \) \
  -gravity center -compose Over -composite \
  "$TMP_DIR/adaptive_foreground.png"

# Adaptive monochrome (1024x1024): white silhouette isolating ONLY the bright parabolic arc & star
magick -size 1024x1024 xc:black \
  \( "$TMP_DIR/art_core.png" -resize 700x700 \) -gravity center -compose Over -composite \
  -alpha off -colorspace Gray -level 16%,78% \
  \( -size 1024x1024 xc:black -fill white -draw "roundrectangle 190,190 834,834 120,120" -blur 0x14 \) \
  -compose Multiply -composite \
  "$TMP_DIR/mono_alpha.png"

magick -size 1024x1024 xc:white "$TMP_DIR/mono_alpha.png" \
  -alpha off -compose CopyOpacity -composite \
  "$TMP_DIR/adaptive_monochrome.png"

echo "==> Generating Android launcher icons..."
declare -A LEGACY_SIZES=( [mdpi]=48 [hdpi]=72 [xhdpi]=96 [xxhdpi]=144 [xxxhdpi]=192 )
declare -A ADAPTIVE_SIZES=( [mdpi]=108 [hdpi]=162 [xhdpi]=216 [xxhdpi]=324 [xxxhdpi]=432 )

for dpi in "${!LEGACY_SIZES[@]}"; do
  mkdir -p "$RES_DIR/mipmap-$dpi"
  lsz="${LEGACY_SIZES[$dpi]}"
  asz="${ADAPTIVE_SIZES[$dpi]}"
  magick "$TMP_DIR/master_squircle.png" -resize "${lsz}x${lsz}" "$RES_DIR/mipmap-$dpi/ic_launcher.png"
  magick "$TMP_DIR/master_round.png" -resize "${lsz}x${lsz}" "$RES_DIR/mipmap-$dpi/ic_launcher_round.png"
  magick "$TMP_DIR/adaptive_foreground.png" -resize "${asz}x${asz}" "$RES_DIR/mipmap-$dpi/ic_launcher_foreground.png"
  magick "$TMP_DIR/adaptive_monochrome.png" -resize "${asz}x${asz}" "$RES_DIR/mipmap-$dpi/ic_launcher_monochrome.png"
done

echo "==> Generating Flutter in-app logo asset..."
mkdir -p "$FLUTTER_DIR/assets/images"
magick "$TMP_DIR/master_squircle.png" -resize 256x256 "$FLUTTER_DIR/assets/images/parabola_logo.png"

echo "==> Generating Web icons..."
mkdir -p "$FLUTTER_DIR/web/icons"
magick "$TMP_DIR/master_squircle.png" -resize 32x32 "$FLUTTER_DIR/web/favicon.png"
magick "$TMP_DIR/master_squircle.png" -resize 192x192 "$FLUTTER_DIR/web/icons/Icon-192.png"
magick "$TMP_DIR/master_squircle.png" -resize 512x512 "$FLUTTER_DIR/web/icons/Icon-512.png"
magick "$TMP_DIR/master_fullbleed.png" -resize 192x192 "$FLUTTER_DIR/web/icons/Icon-maskable-192.png"
magick "$TMP_DIR/master_fullbleed.png" -resize 512x512 "$FLUTTER_DIR/web/icons/Icon-maskable-512.png"

echo "==> Generating iOS & macOS icons..."
IOS_DIR="$FLUTTER_DIR/ios/Runner/Assets.xcassets/AppIcon.appiconset"
if [ -d "$IOS_DIR" ]; then
  declare -A IOS_MAP=(
    ["Icon-App-20x20@1x.png"]=20
    ["Icon-App-20x20@2x.png"]=40
    ["Icon-App-20x20@3x.png"]=60
    ["Icon-App-29x29@1x.png"]=29
    ["Icon-App-29x29@2x.png"]=58
    ["Icon-App-29x29@3x.png"]=87
    ["Icon-App-40x40@1x.png"]=40
    ["Icon-App-40x40@2x.png"]=80
    ["Icon-App-40x40@3x.png"]=120
    ["Icon-App-60x60@2x.png"]=120
    ["Icon-App-60x60@3x.png"]=180
    ["Icon-App-76x76@1x.png"]=76
    ["Icon-App-76x76@2x.png"]=152
    ["Icon-App-83.5x83.5@2x.png"]=167
    ["Icon-App-1024x1024@1x.png"]=1024
  )
  for fname in "${!IOS_MAP[@]}"; do
    sz="${IOS_MAP[$fname]}"
    magick "$TMP_DIR/master_fullbleed.png" -resize "${sz}x${sz}" -alpha off "$IOS_DIR/$fname"
  done
fi

IOS_LAUNCH_DIR="$FLUTTER_DIR/ios/Runner/Assets.xcassets/LaunchImage.imageset"
if [ -d "$IOS_LAUNCH_DIR" ]; then
  magick "$TMP_DIR/master_squircle.png" -resize 128x128 "$IOS_LAUNCH_DIR/LaunchImage.png"
  magick "$TMP_DIR/master_squircle.png" -resize 256x256 "$IOS_LAUNCH_DIR/LaunchImage@2x.png"
  magick "$TMP_DIR/master_squircle.png" -resize 384x384 "$IOS_LAUNCH_DIR/LaunchImage@3x.png"
fi

MACOS_DIR="$FLUTTER_DIR/macos/Runner/Assets.xcassets/AppIcon.appiconset"
if [ -d "$MACOS_DIR" ]; then
  for sz in 16 32 64 128 256 512 1024; do
    magick "$TMP_DIR/master_squircle.png" -resize "${sz}x${sz}" "$MACOS_DIR/app_icon_${sz}.png"
  done
fi

echo "==> Generating Windows app_icon.ico..."
WIN_ICO="$FLUTTER_DIR/windows/runner/resources/app_icon.ico"
if [ -d "$(dirname "$WIN_ICO")" ]; then
  magick "$TMP_DIR/master_squircle.png" -define icon:auto-resize=256,128,64,48,32,16 "$WIN_ICO"
fi

echo "==> All platform icons generated cleanly from logo.png."
