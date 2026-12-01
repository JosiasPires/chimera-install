#!/bin/sh
# mojito bar, laid out like the waybar config from JosiasPires/dotfiles:
#   left: clock        right: network, temperature, battery
# colours from the same palette (#242424 background, #D4BE98 foreground)
# mojito is a lemonbar-compatible bar: %{l}...%{r}... and %%{F...} colours.

FONT=${MOJITO_FONT:-"SpaceMono Nerd Font:size=11"}
HEIGHT=${MOJITO_HEIGHT:-30}
WIDTH=${MOJITO_WIDTH:-$(($(cat /sys/class/drm/*/modes 2>/dev/null | head -1 | cut -dx -f1 2>/dev/null || echo 1920) - 8))}
BG=${MOJITO_BG:-242424}
FG=${MOJITO_FG:-D4BE98}
ACCENT=${MOJITO_ACCENT:-7DAEA3}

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
        printf '%s%%' "$(cat "$cap")"
        return
    done
    printf ''
}

while :; do
    printf '%%{l}  %s %%{r}%s  %s  %s %s  \n' \
        "$(date '+%Y-%m-%d %H:%M')" \
        "$(get_net)" "$(get_temp)" "$(get_bat)" ""
    sleep 2
done | mojito -f "$FONT" -g "${WIDTH}x${HEIGHT}+4+4" -B "$BG" -F "$FG"
