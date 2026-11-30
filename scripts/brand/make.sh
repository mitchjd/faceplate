#!/bin/sh
# Draws the icon and logo into docs/brand/, then packs the app icons: Faceplate.icns for the Mac and
# Faceplate.ico for Windows. Usage: scripts/brand/make.sh
set -eu
cd "$(dirname "$0")/../.."
OUT=docs/brand
TMP=$(mktemp -d)
mkdir -p $OUT $TMP/sizes $TMP/mac
swiftc -O -parse-as-library -o $TMP/brand scripts/brand/brand.swift Sources/NeonCore/SegmentText.swift
$TMP/brand $TMP >/dev/null
rm -f $OUT/banner.png
cp $TMP/icon-1024.png $TMP/banner-dark.png $TMP/banner-light.png $TMP/wordmark.png $OUT/

# macOS: an iconset of each size at 1x and 2x, from the icons on their dark backing.
SET=$TMP/Faceplate.iconset
mkdir -p $SET
for s in 16 32 128 256 512; do
  cp $TMP/mac/icon-$s.png $SET/icon_${s}x${s}.png
  cp $TMP/mac/icon-$((s * 2)).png $SET/icon_${s}x${s}@2x.png
done
iconutil -c icns $SET -o $OUT/Faceplate.icns

# Windows: an .ico holding each size as PNG, which Windows Vista and later read.
python3 -I scripts/brand/ico.py $OUT/Faceplate.ico $TMP/sizes/icon-16.png $TMP/sizes/icon-24.png \
  $TMP/sizes/icon-32.png $TMP/sizes/icon-48.png $TMP/sizes/icon-64.png $TMP/sizes/icon-128.png $TMP/sizes/icon-256.png
rm -rf $TMP
ls $OUT
