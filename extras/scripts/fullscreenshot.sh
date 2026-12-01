#!/bin/sh
# Whole-screen screenshot (Print key), the river binding with swcsnap:
#   swcsnap image <ppm>  ->  imagemagick or ffmpeg  ->  png
#
# swcsnap ships with neuswc (it is part of the compositor, not a wlroots tool),
# so no root and no grim are needed: it talks to the compositor directly.
set -u
OUT=${1:-"$HOME/Pictures/screenshots/$(date +%Y-%m-%dT%H-%M-%S).png"}
TMP="${TMPDIR:-/tmp}/swcsnap-$$.ppm"
mkdir -p "$(dirname "$OUT")"
command -v swcsnap >/dev/null 2>&1 || { echo "fullscreenshot: swcsnap missing" >&2; exit 1; }
swcsnap image "$TMP" || exit 1
if command -v magick >/dev/null 2>&1; then
    magick "$TMP" "$OUT" || exit 1
elif command -v ffmpeg >/dev/null 2>&1; then
    ffmpeg -hide_banner -loglevel error -y -i "$TMP" "$OUT" || exit 1
else
    # no converter installed: keep the PPM, named honestly
    OUT="${OUT%.png}.ppm"
    mv "$TMP" "$OUT" || exit 1
    echo 'fullscreenshot: no imagemagick or ffmpeg, saved as PPM' >&2
fi
rm -f "$TMP"
printf '%s\n' "$OUT"
