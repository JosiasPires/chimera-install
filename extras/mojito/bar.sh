#!/bin/sh
# mojito bar, laid out like the waybar config in JosiasPires/dotfiles:
#   modules-left   : clock           (format "{:%H:%M, %d/%m/%Y}")
#   modules-center : workspace tags  (runes, the focused one highlighted)
#   modules-right  : network, temperature, battery
# Same palette as the dotfiles: 282828 background, D4BE98 text, D8A657 focused
# tag, and a 3px bottom border in 3C3836.
#
# mojito is lemonbar-compatible: %{l}/%{c}/%{r} sections, %{F#rrggbb} colour.
# It reads one line per frame from stdin and redraws.

FONT=${MOJITO_FONT:-"SpaceMono Nerd Font:size=13"}
HEIGHT=${MOJITO_HEIGHT:-30}
BG=${MOJITO_BG:-282828}
FG=${MOJITO_FG:-D4BE98}
TAG_ACTIVE=${MOJITO_TAG_ACTIVE:-D8A657}
TAG_BG=${MOJITO_TAG_BG:-3C3836}
BORDER=${MOJITO_BORDER:-3C3836}

# The dotfiles use Runic labels (ᚠ ᚢ ᚦ ᚨ ᚱ); mojito draws with one font and no
# fallback, so those glyphs come out blank unless the chosen font carries them.
# Numbers are the safe default; set MOJITO_TAGS='ᚠ ᚢ ᚦ ᚨ ᚱ' to try runes.
TAGS=${MOJITO_TAGS:-'1 2 3 4 5 6 7 8 9'}

WIDTH=${MOJITO_WIDTH:-$(
    m=$(cat /sys/class/drm/*/modes 2>/dev/null | head -1)
    if [ -n "$m" ]; then echo "${m%%x*}"; else echo 1920; fi
)}

get_net() {
    for d in /sys/class/net/*; do
        n=${d##*/}
        [ "$n" = lo ] && continue
        [ "$(cat "$d/operstate" 2>/dev/null)" = up ] || continue
        printf '%s' "$n"
        return
    done
    printf 'offline'
}

get_temp() {
    for z in /sys/class/thermal/thermal_zone*/temp /sys/class/hwmon/hwmon*/temp1_input; do
        [ -r "$z" ] || continue
        t=$(cat "$z" 2>/dev/null)
        case $t in ''|*[!0-9]*) continue ;; esac
        [ "$t" -gt 1000 ] && t=$((t / 1000))
        printf '%s°C' "$t"
        return
    done
    printf 'n/a'
}

get_bat() {
    for cap in /sys/class/power_supply/BAT*/capacity; do
        [ -r "$cap" ] || continue
        c=$(cat "$cap" 2>/dev/null)
        case $c in ''|*[!0-9]*) continue ;; esac
        if [ "$c" -ge 90 ]; then i='󰂂'
        elif [ "$c" -ge 70 ]; then i='󰂀'
        elif [ "$c" -ge 50 ]; then i='󰁾'
        elif [ "$c" -ge 30 ]; then i='󰁼'
        else i='󰁺'
        fi
        printf '%s%% %s' "$c" "$i"
        return
    done
    printf ''
}

# bswc answers "ok <current> <total>" to `bswcctl get_workspace`
get_ws() {
    _w=$(bswcctl get_workspace 2>/dev/null) || { echo '0 0'; return; }
    case $_w in
        ok\ *) set -- $_w; echo "$2 $3" ;;
        *) echo '0 0' ;;
    esac
}

render_tags() {
    cur=$1
    total=$2
    case $total in ''|*[!0-9]*) total=5 ;; esac
    [ "$total" -gt 0 ] || total=5
    i=0
    for rune in $TAGS; do
        i=$((i + 1))
        [ "$i" -gt "$total" ] && break
        if [ "$i" = "$cur" ]; then
            # waybar marks the focused tag with an underline in color3; a bg
            # block plus the accent colour reads much better on a text bar
            printf '%%{B#%s}%%{F#%s} %s %%{B#%s}%%{F#%s} ' \
                "$TAG_BG" "$TAG_ACTIVE" "$rune" "$BG" "$FG"

        else
            printf '%%{F#%s}%s ' "$FG" "$rune"
        fi
    done
    printf '%%{F#%s}' "$FG"
}

while :; do
    set -- $(get_ws)
    printf '%%{l}  %s   %%{c} %s  %%{r} %s   %s   %s \n' \
        "$(date '+%H:%M, %d/%m/%Y')" \
        "$(render_tags "$1" "$2")" \
        "$(get_net)" "$(get_temp)" "$(get_bat)"
    sleep 2
done | mojito -p -f "$FONT" -g "${WIDTH}x${HEIGHT}+4+4" \
        -B "$BG" -F "$FG" -u 3 -U "$BORDER"
