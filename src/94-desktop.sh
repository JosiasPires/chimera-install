finish_wayland_stack() {
    # charawc keeps one Lua file per user: $XDG_CONFIG_HOME/charawc/config.lua,
    # else ~/.config/charawc/config.lua. The file *returns* a table -- a bare
    # `mod = "logo"` at the top level is not merged, it is ignored along with
    # everything else, and the session starts on the built-in defaults (one
    # yellow ring, no bar, no wallpaper), which looks like a half-installed
    # desktop rather than a broken config.
    _conf="$_h/.config/charawc/config.lua"
    mkdir -p "$TARGET$(dirname "$_conf")"

    # charawc loads the wallpaper through libspng: PNG only. The default
    # wallpaper is a JPEG, so it is converted here when something can do it and
    # left out of the config when nothing can -- the desktop is then the solid
    # background colour instead of a silent no-op pointing at a file that will
    # never load.
    _wppic=""
    if [ -n "$WALLPAPER_FILE" ] && [ -f "$TARGET$WALLPAPER_FILE" ]; then
        case $WALLPAPER_FILE in
            *.png|*.PNG) _wppic=$WALLPAPER_FILE ;;
            *)
                _wpbase=${WALLPAPER_FILE%.*}
                if tchroot "command -v magick >/dev/null 2>&1 ||
                            command -v convert >/dev/null 2>&1"; then
                    _conv=magick
                    tchroot "command -v magick >/dev/null 2>&1" || _conv=convert
                    if tchroot "$_conv '$WALLPAPER_FILE' '$_wpbase.png'"; then
                        _wppic="$_wpbase.png"
                        info "wallpaper converted to PNG for charawc: $_wppic"
                    else
                        warn "could not convert $WALLPAPER_FILE to PNG; no wallpaper"
                    fi
                else
                    warn "no ImageMagick: charawc needs PNG and the wallpaper is ${WALLPAPER_FILE##*.}"
                fi
                ;;
        esac
    fi

    cat >"$TARGET$_conf" <<EOLUA
-- written by chimera-install: charaWC configuration
-- The file returns one table; unknown settings are an error, so a typo is
-- reported with its line. Reload with super+shift+r (keeps the session up).
return {
    mod = "logo",

    appearance = {
        cursor = { theme = "Adwaita", size = 24 },
        -- no compositor-drawn titlebars; the overview card footer labels are
        -- a separate thing and stay on
        titlebar = { enabled = false },
        -- focused/unfocused rings follow the river palette (wallust's
        -- foreground and its darkened fallback); width 1 like river
        rings = {
            {
                width = 1,
                focused = os.getenv("WALLUST_RING_FOCUSED") or "#D4BE98",
                unfocused = os.getenv("WALLUST_RING_UNFOCUSED") or "#7F725B",
            },
        },
EOLUA
    if [ -n "$_wppic" ]; then
        cat >>"$TARGET$_conf" <<EOLUA
        wallpaper = {
            path = "$_wppic",
            mode = "fill",
            background = os.getenv("WALLUST_BAR_BACKGROUND") or "#282828",
        },
EOLUA
    fi
    cat >>"$TARGET$_conf" <<'EOLUA'
    },

    -- the bar is a separate program (charabar) that charaWC starts, stops and
    -- restarts with the session, given the values it validated here
    -- charabar: closest match to the waybar layout (clock left, tags centre,
    -- status right), same font, height, colours and per-module spacing; colours
    -- come from wallust via start-charawc.sh and fall back to gruvbox.
    -- (no tray/temperature modules yet)
    bar = {
        enabled = true,
        position = "top",
        layer = "top",
        exclusive = true,
        height = 30,
        padding = 10,
        spacing = 4,
        font = "SpaceMono Nerd Font Propo 10",
        background = os.getenv("WALLUST_BAR_BACKGROUND") or "#282828",
        foreground = os.getenv("WALLUST_BAR_FOREGROUND") or "#D4BE98",
        accent = os.getenv("WALLUST_BAR_ACCENT") or "#D8A657",
        muted = os.getenv("WALLUST_BAR_MUTED") or "#3C3836",
        modules = {
            left = { "clock" },
            center = { "workspaces" },
            right = { "battery", "network", "volume", "brightness" },
        },
        clock = { format = "%H:%M, %d/%m/%Y", interval = 30 },
        workspaces = { count = 9, format = "%n" },
        -- W<quality> on wifi, E on ethernet, --- when offline
        network = { format_wifi = "W%q", format_ethernet = "E", format_offline = "---", interval = 5 },
        -- percentage, plus ↑ charging / ↓ discharging (%a)
        battery = { format = "%p%%a", interval = 10 },
        volume = { format = "V%p", format_muted = "Muted", interval = 0 },
        brightness = { format = "B%p", interval = 2 },
    },

    -- charaWC floats by default; this desktop tiles. gaps are real insets and
    -- the bar keeps windows out through its exclusive zone, so the outer gap no
    -- longer has to make room for it (that is what the old stack got wrong).
    tiling = {
        enabled = true,
        layout = "master",
        -- river: rivertile -view-padding 6 -outer-padding 6, main-ratio 0.5
        gaps = { inner = 6, outer = 6 },
        smart_gaps = false,
        master = { count = 1, ratio = 50, side = "left" },
        resize_step = 40,
        insert = "after_focus",
    },

    -- mod+Tab overview: card footer labels (not titlebars) are drawn below
    -- each card; the labels are cached in a backend buffer and invalidated
    -- when the title, size, scale or selection changes.
    overview = {
        scope = "monitor",
        gaps = { inner = 8, outer = 30 },
        include_minimized = true,
        labels = true,
    },

    bindings = {
EOLUA

    cat >>"$TARGET$_conf" <<'EOLUA'
        -- river-compatible core bindings (mod = Super)
        { key = "mod+t", spawn = { "footclient" } },
        { key = "mod+Return", action = "tile_promote" },
        { key = "mod+q", action = "close" },
        { key = "mod+shift+q", action = "quit" },
        { key = "mod+shift+f", action = "maximize" },
        { key = "alt+Return", action = "fullscreen" },
        { key = "mod+w", action = "tile" },
        { key = "mod+Tab", action = "overview" },
        { key = "mod+m", action = "minimize" },
        { key = "mod+n", action = "restore" },
        { key = "mod+c", action = "center" },
        { key = "mod+ctrl+Left", action = "focus_prev" },
        { key = "mod+ctrl+Right", action = "focus_next" },
        { key = "mod+ctrl+Up", action = "focus_up" },
        { key = "mod+ctrl+Down", action = "focus_down" },
        -- river: Super+Shift+H/L main-count +1/-1, Left/Right main-ratio +-0.05
        { key = "mod+shift+h", action = "tile_master_count", args = { 1 } },
        { key = "mod+shift+l", action = "tile_master_count", args = { -1 } },
        { key = "mod+shift+Left", action = "tile_master_ratio", args = { -5 } },
        { key = "mod+shift+Right", action = "tile_master_ratio", args = { 5 } },
        { key = "mod+alt+Left", action = "tile_move_left" },
        { key = "mod+alt+Right", action = "tile_move_right" },
        { key = "mod+alt+Up", action = "tile_move_up" },
        { key = "mod+alt+Down", action = "tile_move_down" },
        { key = "mod+alt+shift+Left", action = "tile_resize_left", args = { 100 } },
        { key = "mod+alt+shift+Right", action = "tile_resize_right", args = { 100 } },
        { key = "mod+alt+shift+Up", action = "tile_resize_up", args = { 100 } },
        { key = "mod+alt+shift+Down", action = "tile_resize_down", args = { 100 } },
        { key = "mod+shift+j", action = "tile_move_down" },
        { key = "mod+shift+k", action = "tile_move_up" },
        { key = "mod+ctrl+h", action = "tile_resize_left" },
        { key = "mod+ctrl+l", action = "tile_resize_right" },
        { key = "mod+ctrl+k", action = "tile_resize_up" },
        { key = "mod+ctrl+j", action = "tile_resize_down" },
        { key = "mod+o", action = "tile_promote" },
        { key = "mod+shift+r", action = "reload" },
        { key = "mod+shift+t", action = "tile_workspace" },
        { key = "mod+space", action = "tile_layout_next" },
        -- media / brightness keys: volume uses wpctl (wireplumber) -- pamixer is
        -- not packaged in Chimera; pkill -USR1 updates charabar's volume module
        { key = "XF86AudioRaiseVolume", spawn = { "sh", "-c", "wpctl set-volume @DEFAULT_SINK@ 5%+; pkill -USR1 -x charabar 2>/dev/null" } },
        { key = "XF86AudioLowerVolume", spawn = { "sh", "-c", "wpctl set-volume @DEFAULT_SINK@ 5%-; pkill -USR1 -x charabar 2>/dev/null" } },
        { key = "XF86AudioMute", spawn = { "sh", "-c", "wpctl set-mute @DEFAULT_SINK@ toggle; pkill -USR1 -x charabar 2>/dev/null" } },
        { key = "XF86MonBrightnessUp", spawn = { "sh", "-c", "brightnessctl set +5%; pkill -USR1 -x charabar 2>/dev/null" } },
        { key = "XF86MonBrightnessDown", spawn = { "sh", "-c", "brightnessctl set 5%-; pkill -USR1 -x charabar 2>/dev/null" } },
        { key = "XF86AudioPlay", spawn = { "playerctl", "play-pause" } },
        { key = "XF86AudioMedia", spawn = { "playerctl", "play-pause" } },
        { key = "XF86AudioPrev", spawn = { "playerctl", "previous" } },
        { key = "XF86AudioNext", spawn = { "playerctl", "next" } },
EOLUA

    if [ "$ROFI" = yes ]; then
        cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+d", spawn = { "sh", "-c", "~/.local/bin/rofi -show drun" } },
        { key = "mod+a", spawn = { "sh", "-c", "~/.local/bin/rofi -show drun" } },
EOLUA
    fi
    if [ "$ROFI" = yes ] && [ "$ROFI_EMOJI" = yes ]; then
        # spawn the wrapper with an absolute path: rofi parses -modi with
        # g_shell_parse_argv and runs the command directly, so a leading ~ in
        # "emoji:~/.local/bin/rofi-emoji" is taken literally and never expands
        printf '        { key = "mod+period", spawn = { "%s/.local/bin/emoji" } },\n' "$_h" >>"$TARGET$_conf"
    fi
    if [ "$CLIPHIST" = yes ]; then
        printf '        { key = "mod+v", spawn = { "sh", "-c", "~/.local/bin/clipboard" } },\n' >>"$TARGET$_conf"
    fi
    if [ "$ROFI" = yes ]; then
        cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+BackSpace", spawn = { "sh", "-c", "~/.local/bin/powermenu" } },
EOLUA
    fi
    if [ "$BROWSER" = librewolf ]; then
        # river uses Super+F for the browser; maximize moved to Super+Shift+F
        cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+f", spawn = { "librewolf" } },
EOLUA
    else
        cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+f", action = "maximize" },
EOLUA
    fi
    case $FILEMANAGER in
        thunar)
            cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+e", spawn = { "thunar" } },
EOLUA
            ;;
        luciole)
            cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+e", spawn = { "luciole" } },
EOLUA
            ;;
    esac
    if [ "$SCREENSHOT" = grim ]; then
        cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+p", spawn = { "sh", "-c", "~/.local/bin/screenshot-area.sh" } },
        { key = "Print", spawn = { "sh", "-c", "~/.local/bin/screenshot-full.sh" } },
EOLUA
    fi
    if [ "$LOCKER" = swaylock ]; then
        cat >>"$TARGET$_conf" <<'EOLUA'
        { key = "mod+l", spawn = { "sh", "-c", "~/.local/bin/swaylock -f" } },
EOLUA
    fi
    {
        for _w in 1 2 3 4 5 6 7 8 9; do
            printf '        { key = "mod+%s", action = "workspace", args = { %s } },\n' "$_w" "$_w"
            printf '        { key = "mod+shift+%s", action = "move_workspace", args = { %s } },\n' "$_w" "$_w"
        done
        printf '    },\n\n'
        printf '    -- started with the session, stopped with it; `exec` runs again on every reload\n'
        printf '    -- foot --server is the terminal server; the mod+t binding runs footclient\n'
        printf '    exec_once = {\n'
        printf '        { "foot", "--server" },\n'
        [ "$NOTIFIER" != none ] && printf '        { "%s" },\n' "$NOTIFIER"
        if [ "$CLIPHIST" = yes ]; then
            printf '        { "wl-paste", "--type", "text", "--watch", "cliphist", "store" },\n'
            printf '        { "wl-paste", "--type", "image", "--watch", "cliphist", "store" },\n'
        fi
        printf '    },\n'
        printf '}\n'
    } >>"$TARGET$_conf"

    chmod 644 "$TARGET$_conf"

    # charawc validates as it loads and treats an unknown key as an error, which
    # is exactly what caught a config that looked fine and did nothing: the whole
    # table was ignored because it was not returned. Ask the compositor itself.
    if tchroot "command -v charawc >/dev/null 2>&1"; then
        # charawc -C exits 0 even when it gives up on the file: an unknown
        # action prints a warning and the session falls back to the built-in
        # defaults, which is a working compositor with no bar and no wallpaper --
        # exactly what a broken config looks like from the outside. So the
        # output is what gets checked, not the exit status.
        _cfgout=$(tchroot_out "charawc -C -c '$_conf' 2>&1")
        if printf '%s' "$_cfgout" | grep -qiE "unknown|not applied|error|fail"; then
            warn "charawc did not accept the generated config:"
            printf '%s\n' "$_cfgout" | sed 's/^/    /' >&2
        elif [ -n "$_cfgout" ]; then
            info "config.lua checked by charawc -C:"
            printf '%s\n' "$_cfgout" | sed 's/^/    /'
        else
            info "config.lua accepted by charawc -C"
        fi
    fi

    info "charawc config: $_conf (user ${USER_NAME:-root})"

    # the session launcher: swc-launch takes the DRM device and the VT, so this
    # has to run on a real console, never over ssh
    mkdir -p "$TARGET$_h"
    cat >"$TARGET$_h/start-charawc.sh" <<'EOS'
#!/bin/sh
# Start charaWC on the current tty.
#
# swc-launch talks to swc (setuid root), which opens the DRM and input devices and
# does the VT switching, so no video/render/input group membership is needed.
: "${XDG_RUNTIME_DIR:=/run/user/$(id -u)}"
export XDG_RUNTIME_DIR
[ -d "$XDG_RUNTIME_DIR" ] || {
    XDG_RUNTIME_DIR=/tmp/xdg-$(id -u)
    export XDG_RUNTIME_DIR
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
}
# DRM backend chosen at install time: @CHARAWC_DRIVER@ (gbm, amdgpu or dumb).
# neuwld tries gbm, amdgpu, intel, nouveau, dumb in that order; setting
# WLD_DRM_DRIVER restricts it to the chosen backend. Override for one session:
#   CHARAWC_DRIVER=gbm ~/start-charawc.sh      # Mesa EGL
#   CHARAWC_DRIVER=amdgpu ~/start-charawc.sh   # 2D SDMA 4.x
#   CHARAWC_DRIVER=dumb ~/start-charawc.sh     # software
CHARAWC_DRIVER=${CHARAWC_DRIVER:-@CHARAWC_DRIVER@}
WLD_DRM_DRIVER=$CHARAWC_DRIVER
export WLD_DRM_DRIVER
export TERMINAL=footclient
export MOZ_ENABLE_WAYLAND=1
# Wayland/XKB layout chosen at install time (libxkbcommon reads these in
# charaWC/neuswc, foot, GTK/Qt clients and swaylock). Override per session:
#   XKB_DEFAULT_LAYOUT=us XKB_DEFAULT_VARIANT=colemak ~/start-charawc.sh
export XKB_DEFAULT_LAYOUT=${XKB_DEFAULT_LAYOUT:-@XKBLAYOUT@}
if [ -n "@XKBVARIANT@" ]; then
    export XKB_DEFAULT_VARIANT=${XKB_DEFAULT_VARIANT:-@XKBVARIANT@}
fi
# libxkbcommon rejects the whole keymap if the variant is missing (for example
# us(us)); fall back to the plain layout instead of dying in the seat.
case ${XKB_DEFAULT_VARIANT:-} in
    ''|*[!a-zA-Z0-9_]*) ;;
    *)
        case ${XKB_DEFAULT_LAYOUT:-} in
            ''|*,*) ;;
            *)
                _xkb_sym=/usr/share/X11/xkb/symbols/$XKB_DEFAULT_LAYOUT
                if [ -f "$_xkb_sym" ] &&
                   ! grep -qE "^[[:space:]]*xkb_symbols[[:space:]]+\"$XKB_DEFAULT_VARIANT\"" "$_xkb_sym"; then
                    echo "xkb: variant '$XKB_DEFAULT_VARIANT' not found in $_xkb_sym; using plain layout"
                    unset XKB_DEFAULT_VARIANT
                fi
                ;;
        esac
        ;;
esac
export XDG_SESSION_TYPE=wayland
export XDG_CURRENT_DESKTOP=charawc

# A session bus: mako, the portals and anything else built on D-Bus fail to
# connect without one, and the compositor does not start it (its own
# charawc-session entry does, and this launcher replaces that entry).
_bus_pid=""
if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && command -v dbus-daemon >/dev/null 2>&1; then
    _bus=$(dbus-daemon --session --fork --print-address=1 --print-pid=1 2>/dev/null)
    DBUS_SESSION_BUS_ADDRESS=$(printf '%s\n' "$_bus" | sed -n 1p)
    _bus_pid=$(printf '%s\n' "$_bus" | sed -n 2p)
    export DBUS_SESSION_BUS_ADDRESS
    [ -n "$_bus_pid" ] && trap '[ -n "$_bus_pid" ] && kill "$_bus_pid" 2>/dev/null' EXIT
    command -v dbus-update-activation-environment >/dev/null 2>&1 &&
        dbus-update-activation-environment --systemd \
            DISPLAY WAYLAND_DISPLAY XDG_CURRENT_DESKTOP XDG_SESSION_TYPE 2>/dev/null || true
fi

if ! ls /dev/dri/card* >/dev/null 2>&1; then
    echo "no /dev/dri/card*: charaWC needs a DRM device."
    echo "In a VM the display has to be virtio-gpu."
    exit 0
fi

# a killed compositor leaves wayland-0 and wayland-0.lock behind; without
# clearing them the check below sees the stale path and the clients all connect
# to nothing
if ! pgrep -x charawc >/dev/null 2>&1; then
    rm -f "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null || true
fi

# The runtime directory is wiped at reboot and a blank desktop is exactly the
# case where nobody can answer "what did the compositor say?". Keep the log
# somewhere that survives, and fall back to the runtime one if it cannot be
# written.
_logdir="$HOME/.config/charawc/log"
mkdir -p "$_logdir" 2>/dev/null || true
_log="$_logdir/charawc.log"
if ! : >"$_log" 2>/dev/null; then
    _log="$XDG_RUNTIME_DIR/charawc.log"
fi

# The palette is generated at install time (and when you run wallust by hand);
# the launcher only sources the last generated env so config.lua gets the
# bar/ring colours. It deliberately does not run wallust again on login, so a
# fixed palette is not overwritten by the default wallpaper.
if [ -r "$HOME/.config/charawc/wallust.env" ]; then
    . "$HOME/.config/charawc/wallust.env"
fi

if [ -S /dev/log ] && command -v logger >/dev/null 2>&1; then
    swc-launch charawc 2>&1 | tee -a "$_log" | logger -t charawc &
else
    swc-launch charawc >>"$_log" 2>&1 &
fi

# wait for whichever socket appears: wayland-0 normally, wayland-1 after a
# restart that left the old one behind
_i=0
_sock=""
while [ "$_i" -lt 50 ]; do
    _sock=$(ls "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null | grep -v '\.lock$' | head -1)
    [ -n "$_sock" ] && [ -S "$_sock" ] && break
    _sock=""
    sleep 0.1
    _i=$((_i + 1))
done

if [ -z "$_sock" ] || [ ! -S "$_sock" ]; then
    echo "charawc did not come up; last lines of $_log:"
    echo "-------------------------------------------------------------"
    tail -n 25 "$_log" 2>/dev/null
    echo "-------------------------------------------------------------"
    echo "swc-launch needs the setuid helper: ls -l $(command -v swc-launch)"
    echo "run ~/start-charawc.sh once the cause is fixed; 'exit' returns to the prompt"
    exit 0
fi

export WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-$(basename "$_sock")}

# Programs that should start with the session belong in exec_once in
# ~/.config/charawc/config.lua: the compositor starts them itself, keeps them
# across a reload and stops them when it exits. This launcher owns nothing but
# the compositor.
wait
EOS
    sed_inplace "$TARGET$_h/start-charawc.sh" "s/@CHARAWC_DRIVER@/$CHARAWC_DRIVER/g"
    sed_inplace "$TARGET$_h/start-charawc.sh" "s/@XKBLAYOUT@/$XKBLAYOUT/g"
    sed_inplace "$TARGET$_h/start-charawc.sh" "s/@XKBVARIANT@/$XKBVARIANT/g"
    chmod 755 "$TARGET$_h/start-charawc.sh"
    tchroot "chown -R '$USER_NAME' '$_h'" 2>/dev/null || true
    info "launcher written to $_h/start-charawc.sh"


    # audio keeps the distribution default: pipewire, wireplumber and
    # pipewire-pulse are started by their user services at login. ~/bin/audio is
    # only a switch, so the stack can be turned off without editing units.
    mkdir -p "$TARGET$_h/bin"
    cat >"$TARGET$_h/bin/audio" <<'EOA'
#!/bin/sh
# audio on|off|status -- pipewire is started at login; this only toggles it
case "$XDG_RUNTIME_DIR" in
    "") XDG_RUNTIME_DIR=/run/user/$(id -u); export XDG_RUNTIME_DIR ;;
esac
[ -d "$XDG_RUNTIME_DIR" ] || { XDG_RUNTIME_DIR=/tmp/runtime-$(id -u); export XDG_RUNTIME_DIR; mkdir -p "$XDG_RUNTIME_DIR"; chmod 700 "$XDG_RUNTIME_DIR"; }
case "$1" in
    on)
        pgrep -x pipewire >/dev/null 2>&1 || (pipewire >/tmp/pipewire.log 2>&1 &)
        sleep 1
        pgrep -x wireplumber >/dev/null 2>&1 || (wireplumber >/tmp/wireplumber.log 2>&1 &)
        sleep 1
        pgrep -x pipewire-pulse >/dev/null 2>&1 || (pipewire-pulse >/tmp/pipewire-pulse.log 2>&1 &)
        ;;
    off)
        pkill -x pipewire-pulse 2>/dev/null
        pkill -x wireplumber 2>/dev/null
        pkill -x pipewire 2>/dev/null
        ;;
    status)
        pgrep -a -x "pipewire|wireplumber|pipewire-pulse" 2>/dev/null || echo "audio: off"
        ls /dev/snd 2>/dev/null || echo "no /dev/snd"
        ;;
    *) echo "usage: audio on|off|status" >&2; exit 1 ;;
esac
EOA
    chmod 755 "$TARGET$_h/bin/audio"



    tchroot "chown -R '$USER_NAME' '$_h/bin' '$_h/start-charawc.sh'" 2>/dev/null || true
    info "wayland stack ready"
}

# ---------------------------------------------------------------------------
# palette
# ---------------------------------------------------------------------------
