#!/bin/sh
# Whole-screen screenshot (Print key), the river binding but with swcsnap:
#   swcsnap image <ppm>   ->  imagemagick  ->  png
set -u
OUT=${1:-"$HOME/Pictures/screenshots/$(date +%Y-%m-%dT%H-%M-%S).png"}
TMP="${TMPDIR:-/tmp}/swcsnap-$$.ppm"
mkdir -p "$(dirname "$OUT")"
command -v swcsnap >/dev/null 2>&1 || { echo "fullscreenshot: swcsnap missing" >&2; exit 1; }
swcsnap image "$TMP" || exit 1
magick "$TMP" "$OUT" || cp "$TMP" "$OUT"
rm -f "$TMP"
printf '%s\n' "$OUT"
