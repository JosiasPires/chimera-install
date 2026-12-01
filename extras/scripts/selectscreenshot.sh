#!/bin/sh
# Area-select screenshot for neuswc-based compositors.
#
# The recipe is the one from the wayland.fyi guide:
#   chum        prints "X,Y WxH" for the dragged region (swc_select)
#   swcsnap     dumps the whole screen as .ppm (ships with neuswc)
#   magick      converts and crops
#
# chum needs swc_select-client-protocol.h, which is generated in the neuswc
# build tree (/usr/local/src/neuswc/build/protocol/).
set -u

OUT=${1:-"$HOME/screenshot-$(date +%s).png"}
TMP="${TMPDIR:-/tmp}/swcsnap-$$.ppm"

for c in chum swcsnap magick; do
    command -v "$c" >/dev/null 2>&1 || {
        printf 'selectscreenshot: %s not found\n' "$c" >&2
        exit 1
    }
done

# "X,Y WxH" -> "WxH+X+Y", the geometry magick -crop wants
geom=$(chum | awk '{split($1, c, ","); print $2 "+" c[1] "+" c[2]}')
[ -n "$geom" ] || { printf 'selectscreenshot: selection cancelled\n' >&2; exit 1; }

swcsnap image "$TMP" || exit 1
magick "$TMP" -crop "$geom" +repage "$OUT" || magick "$TMP" "$OUT"
rm -f "$TMP"
printf '%s\n' "$OUT"
