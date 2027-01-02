install_extras() {
    [ "$DESKTOP" = yes ] || return 0

    _h=""
    if [ -n "$USER_NAME" ]; then
        _h=$(tchroot_out "eval echo ~$USER_NAME" | tr -d '\r')
    fi
    [ -n "$_h" ] || _h=/root
    _x=/usr/local/src
    tchroot "mkdir -p $_x" 2>/dev/null || true

    # --- packaged ---
    if [ "$ROFI" = yes ]; then
        msg "rofi"
        _rofi_pk="rofi"
        if [ "$ROFI_EMOJI" = yes ]; then
            # wl-copy puts the emoji in the clipboard; noto-emoji draws the glyphs
            _rofi_pk="rofi wl-clipboard unzip fonts-noto-emoji-ttf"
        fi
        tchroot "apk add $_rofi_pk" || warn "could not install rofi"
        mkdir -p "$TARGET$_h/.config/rofi"
        # The look comes from the dotfiles: config.rasi (modes + keys) ends with
        # `@theme "theme"`, theme.rasi is the adi1090x layout, colors.rasi holds
        # the palette. All embedded, no network needed
        # except for the inline photo.
        cat >"$TARGET$_h/.config/rofi/config.rasi" <<'RASICONF'
configuration {
	modes: "window,drun,run,ssh";   /* no emoji: rofi-emoji is not packaged */
	font: "SpaceMono Nerd Font 12";
/*	location: 0;*/
/*	yoffset: 0;*/
/*	xoffset: 0;*/
/*	fixed-num-lines: true;*/
/*	show-icons: false;*/
/*	preview-cmd: ;*/
/*	on-selection-changed: ;*/
/*	on-mode-changed: ;*/
/*	on-entry-accepted: ;*/
/*	on-menu-canceled: ;*/
/*	on-menu-error: ;*/
/*	on-screenshot-taken: ;*/
/*	terminal: "rofi-sensible-terminal";*/
/*	ssh-client: "ssh";*/
/*	ssh-command: "{terminal} -e {ssh-client} {host} [-p {port}]";*/
/*	run-command: "{cmd}";*/
/*	run-list-command: "";*/
/*	run-shell-command: "{terminal} -e {cmd}";*/
/*	window-command: "wmctrl -i -R {window}";*/
/*	window-match-fields: "all";*/
/*	icon-theme: ;*/
/*	drun-match-fields: "name,generic,exec,categories,keywords";*/
/*	drun-categories: ;*/
/*	drun-exclude-categories: ;*/
/*	drun-show-actions: false;*/
/*	drun-display-format: "{name} [<span weight='light' size='small'><i>({generic})</i></span>]";*/
/*	drun-url-launcher: "xdg-open";*/
/*	disable-history: false;*/
/*	ignored-prefixes: "";*/
/*	sort: false;*/
/*	sorting-method: "normal";*/
/*	case-sensitive: false;*/
/*	case-smart: false;*/
/*	cycle: true;*/
/*	sidebar-mode: false;*/
/*	hover-select: false;*/
/*	eh: 1;*/
/*	auto-select: false;*/
/*	parse-hosts: false;*/
/*	parse-known-hosts: true;*/
/*	combi-modes: "window,run";*/
/*	matching: "normal";*/
/*	tokenize: true;*/
/*	m: "-5";*/
/*	filter: ;*/
/*	dpi: -1;*/
/*	threads: 0;*/
/*	scroll-method: 0;*/
/*	window-format: "{w}    {c}   {t}";*/
/*	click-to-exit: true;*/
/*	global-kb: false;*/
/*	max-history-size: 25;*/
/*	combi-hide-mode-prefix: false;*/
/*	combi-display-format: "{mode} {text}";*/
/*	matching-negate-char: '-' /* unsupported */;*/
/*	cache-dir: ;*/
/*	window-thumbnail: false;*/
/*	drun-use-desktop-cache: false;*/
/*	drun-reload-desktop-cache: false;*/
/*	normalize-match: false;*/
/*	steal-focus: false;*/
/*	application-fallback-icon: ;*/
/*	refilter-timeout-limit: 300;*/
/*	xserver-i300-workaround: false;*/
/*	completer-mode: "filebrowser";*/
/*	imdkit: true;*/
/*	pid: "/run/user/1000/rofi.pid";*/
/*	display-window: ;*/
/*	display-run: ;*/
/*	display-ssh: ;*/
/*	display-drun: ;*/
/*	display-combi: ;*/
/*	display-keys: ;*/
/*	display-filebrowser: ;*/
/*	display-recursivebrowser: ;*/
/*	display-emoji: ;*/
/*	kb-primary-paste: "Control+V,Shift+Insert";*/
/*	kb-secondary-paste: "Control+v,Insert";*/
/*	kb-secondary-copy: "Control+c";*/
/*	kb-clear-line: "Control+w";*/
/*	kb-move-front: "Control+a";*/
/*	kb-move-end: "Control+e";*/
/*	kb-move-word-back: "Alt+b,Control+Left";*/
/*	kb-move-word-forward: "Alt+f,Control+Right";*/
/*	kb-move-char-back: "Left,Control+b";*/
/*	kb-move-char-forward: "Right,Control+f";*/
/*	kb-remove-word-back: "Control+Alt+h,Control+BackSpace";*/
/*	kb-remove-word-forward: "Control+Alt+d";*/
/*	kb-remove-char-forward: "Delete,Control+d";*/
/*	kb-remove-char-back: "BackSpace,Shift+BackSpace,Control+h";*/
/*	kb-remove-to-eol: "Control+k";*/
/*	kb-remove-to-sol: "Control+u";*/
/*	kb-accept-entry: "Control+j,Control+m,Return,KP_Enter";*/
/*	kb-accept-custom: "Control+Return";*/
/*	kb-accept-custom-alt: "Control+Shift+Return";*/
/*	kb-accept-alt: "Shift+Return";*/
/*	kb-delete-entry: "Shift+Delete";*/
/*	kb-mode-next: "Shift+Right,Control+Tab";*/
/*	kb-mode-previous: "Shift+Left,Control+ISO_Left_Tab";*/
/*	kb-mode-complete: "Control+l";*/
/*	kb-row-left: "Control+Page_Up";*/
/*	kb-row-right: "Control+Page_Down";*/
/*	kb-row-up: "Up,Control+p";*/
/*	kb-row-down: "Down,Control+n";*/
/*	kb-row-tab: "";*/
/*	kb-element-next: "Tab";*/
/*	kb-element-prev: "ISO_Left_Tab";*/
/*	kb-page-prev: "Page_Up";*/
/*	kb-page-next: "Page_Down";*/
/*	kb-row-first: "Home,KP_Home";*/
/*	kb-row-last: "End,KP_End";*/
/*	kb-row-select: "Control+space";*/
/*	kb-screenshot: "Alt+S";*/
/*	kb-ellipsize: "Alt+period";*/
/*	kb-toggle-case-sensitivity: "grave,dead_grave";*/
/*	kb-toggle-sort: "Alt+grave";*/
/*	kb-cancel: "Escape,Control+g,Control+bracketleft";*/
/*	kb-custom-1: "Alt+1";*/
/*	kb-custom-2: "Alt+2";*/
/*	kb-custom-3: "Alt+3";*/
/*	kb-custom-4: "Alt+4";*/
/*	kb-custom-5: "Alt+5";*/
/*	kb-custom-6: "Alt+6";*/
/*	kb-custom-7: "Alt+7";*/
/*	kb-custom-8: "Alt+8";*/
/*	kb-custom-9: "Alt+9";*/
/*	kb-custom-10: "Alt+0";*/
/*	kb-custom-11: "Alt+exclam";*/
/*	kb-custom-12: "Alt+at";*/
/*	kb-custom-13: "Alt+numbersign";*/
/*	kb-custom-14: "Alt+dollar";*/
/*	kb-custom-15: "Alt+percent";*/
/*	kb-custom-16: "Alt+dead_circumflex";*/
/*	kb-custom-17: "Alt+ampersand";*/
/*	kb-custom-18: "Alt+asterisk";*/
/*	kb-custom-19: "Alt+parenleft";*/
/*	kb-select-1: "Super+1";*/
/*	kb-select-2: "Super+2";*/
/*	kb-select-3: "Super+3";*/
/*	kb-select-4: "Super+4";*/
/*	kb-select-5: "Super+5";*/
/*	kb-select-6: "Super+6";*/
/*	kb-select-7: "Super+7";*/
/*	kb-select-8: "Super+8";*/
/*	kb-select-9: "Super+9";*/
/*	kb-select-10: "Super+0";*/
/*	kb-entry-history-up: "Control+Up";*/
/*	kb-entry-history-down: "Control+Down";*/
/*	kb-matcher-up: "Super+equal";*/
/*	kb-matcher-down: "Super+minus";*/
/*	ml-row-left: "ScrollLeft";*/
/*	ml-row-right: "ScrollRight";*/
/*	ml-row-up: "ScrollUp";*/
/*	ml-row-down: "ScrollDown";*/
/*	me-select-entry: "MousePrimary";*/
/*	me-accept-entry: "MouseDPrimary";*/
/*	me-accept-custom: "Control+MouseDPrimary";*/
  timeout {
      action: "kb-cancel";
      delay:  0;
  }
  filebrowser {
      directories-first: true;
      sorting-method:    "name";
  }
}

@theme "theme"
RASICONF
        cat >"$TARGET$_h/.config/rofi/theme.rasi" <<'RASITHEME'
/**
 *
 * Author : Aditya Shakya (adi1090x)
 * Github : @adi1090x
 * 
 * Rofi Theme File
 * Rofi Version: 1.7.3
 **/

@import "colors"
@import "wallpaper"

/*****----- Configuration -----*****/
configuration {
	modi:                       "drun,run,filebrowser,window";
    show-icons:                 false;
    display-drun:               "";
    display-run:                "";
    display-filebrowser:        "";
    display-window:             "";
	drun-display-format:        "{name}";
	window-format:              "{w} · {c} · {t}";
}

/*****----- Main Window -----*****/
window {
    /* properties for window widget */
    transparency:                "real";
    location:                    center;
    anchor:                      center;
    fullscreen:                  false;
    width:                       400px;
    x-offset:                    0px;
    y-offset:                    0px;

    /* properties for all widgets */
    enabled:                     true;
    border-radius:               0;
    border:			 1px solid;
    border-color:		 @foreground;
    cursor:                      "default";
    background-color:            @background;
}

/*****----- Main Box -----*****/
mainbox {
    enabled:                     true;
    spacing:                     0px;
    background-color:            transparent;
    orientation:                 vertical;
    children:                    [ "inputbar", "listbox" ];
}

listbox {
    spacing:                     20px;
    padding:                     20px;
    background-color:            transparent;
    orientation:                 vertical;
    children:                    [ "message", "listview", "mode-switcher" ];
}

/*****----- Inputbar -----*****/
inputbar {
    enabled:                     true;
    spacing:                     10px;
    padding:                     100px 40px;
    background-color:            transparent;
    text-color:                  @foreground;
    orientation:                 horizontal;
    children:                    [ "textbox-prompt-colon", "entry" ];
}
textbox-prompt-colon {
    enabled:                     false;
    expand:                      false;
    str:                         "";
    padding:                     15px 20px;
    border-radius:               0;
    background-color:            @background;
    text-color:                  inherit;
}
entry {
    enabled:                     true;
    expand:                      true;
    padding:                     12px 16px;
    border-radius:               0;
    background-color:            @background;
    text-color:                  inherit;
    cursor:                      text;
    placeholder:                 "Search";
    placeholder-color:           inherit;
}

/*****----- Mode Switcher -----*****/
mode-switcher{
    enabled:                     true;
    spacing:                     10px;
    background-color:            transparent;
    text-color:                  @foreground;
}
button {
    padding:                     12px;
    border-radius:               0;
    horizontal-align:		 0.5;
    background-color:            @background-alt;
    text-color:                  inherit;
    cursor:                      pointer;
}
button selected {
    background-color:            @foreground;
    text-color:                  @background;
}

/*****----- Listview -----*****/
listview {
    enabled:                     true;
    columns:                     1;
    lines:                       5;
    cycle:                       true;
    dynamic:                     true;
    scrollbar:                   false;
    layout:                      vertical;
    reverse:                     false;
    fixed-height:                true;
    fixed-columns:               true;
    
    spacing:                     10px;
    background-color:            transparent;
    text-color:                  @foreground;
    cursor:                      "default";
}

/*****----- Elements -----*****/
element {
    enabled:                     true;
    spacing:                     10px;
    padding:                     12px;
    border-radius:               0;
    background-color:            transparent;
    text-color:                  @foreground;
    cursor:                      pointer;
}
element normal.normal {
    background-color:            inherit;
    text-color:                  inherit;
}
element normal.urgent {
    background-color:            @urgent;
    text-color:                  @foreground;
}
element normal.active {
    background-color:            @active;
    text-color:                  @foreground;
}
element selected.normal {
    background-color:            @foreground;
    text-color:                  @background;
}
element selected.urgent {
    background-color:            @urgent;
    text-color:                  @foreground;
}
element selected.active {
    background-color:            @urgent;
    text-color:                  @foreground;
}
element-icon {
    background-color:            transparent;
    text-color:                  inherit;
    size:                        32px;
    cursor:                      inherit;
}
element-text {
    background-color:            transparent;
    text-color:                  inherit;
    cursor:                      inherit;
    vertical-align:              0.5;
    horizontal-align:            0.0;
}

/*****----- Message -----*****/
message {
    background-color:            transparent;
}
textbox {
    padding:                     12px;
    border-radius:               100%;
    background-color:            @background-alt;
    text-color:                  @foreground;
    vertical-align:              0.5;
    horizontal-align:            0.0;
}
error-message {
    padding:                     15px;
    border-radius:               0px;
    background-color:            @background;
    text-color:                  @foreground;
}
RASITHEME
        # colors.rasi is written by setup_wallust (wallust run); wallpaper.rasi
        # is refreshed from charaWC's config.lua on every rofi launch so the
        # input-bar photo follows the current wallpaper/background.
        mkdir -p "$TARGET$_h/.local/bin"
        cat >"$TARGET$_h/.config/rofi/wallpaper.rasi" <<'RASIWALL'
/* generated by ~/.local/bin/rofi from ~/.config/charawc/config.lua */
RASIWALL
        cat >"$TARGET$_h/.local/bin/rofi" <<'ROFIWRAP'
#!/bin/sh
# Refresh the rofi input-bar background from charaWC's config.lua, then run
# the real rofi.  Missing/unreadable wallpaper path falls back to the solid
# background defined there; with neither, the input bar stays transparent and
# shows rofi's normal wallust background.
_wall="$HOME/.config/rofi/wallpaper.rasi"
_cfg="$HOME/.config/charawc/config.lua"
_path=
_bg=
[ -r "$HOME/.config/charawc/wallust.env" ] && . "$HOME/.config/charawc/wallust.env"
if [ -r "$_cfg" ]; then
    _lua=
    command -v lua5.4 >/dev/null 2>&1 && _lua=lua5.4
    [ -n "$_lua" ] || { command -v lua >/dev/null 2>&1 && _lua=lua; }
    if [ -n "$_lua" ]; then
        _vals=$("$_lua" - "$_cfg" 2>/dev/null <<'LUA'
local f = loadfile(arg[1])
if not f then os.exit(0) end
local ok, cfg = pcall(f)
if not ok or type(cfg) ~= "table" then os.exit(0) end
local w = type(cfg.appearance) == "table" and cfg.appearance.wallpaper
if type(w) ~= "table" then os.exit(0) end
io.write(tostring(w.path or ""), "\n", tostring(w.background or ""), "\n")
LUA
)
        _nl='
'
        _path=${_vals%%"$_nl"*}
        _rest=${_vals#*"$_nl"}
        _bg=${_rest%%"$_nl"*}
    fi
fi
case $_path in
    "~/"*) _path="$HOME/${_path#\~/}" ;;
    "~") _path="$HOME" ;;
esac
mkdir -p "$HOME/.config/rofi"
_tmp="$_wall.tmp.$$"
if [ -n "$_path" ] && [ -f "$_path" ]; then
    _esc=$(printf '%s' "$_path" | sed 's/\\/\\\\/g; s/"/\\"/g')
    printf 'inputbar {\n    background-image: url("%s", width);\n}\n' "$_esc" >"$_tmp"
elif [ -n "$_bg" ]; then
    _esc=$(printf '%s' "$_bg" | sed 's/[;"\\]//g')
    printf 'inputbar {\n    background-color: %s;\n}\n' "$_esc" >"$_tmp"
else
    printf '/* no wallpaper or background defined in charawc config.lua */\n' >"$_tmp"
fi
mv -f "$_tmp" "$_wall"
exec /usr/bin/rofi "$@"
ROFIWRAP
        chmod 755 "$TARGET$_h/.local/bin/rofi"

        if [ "$ROFI_EMOJI" = yes ]; then
            # rofi has no built-in emoji mode (Chimera does not package
            # rofi-emoji): script mode + wl-copy is the whole feature, ~150 lines
            mkdir -p "$TARGET$_h/.local/bin" "$TARGET$_h/.local/share/rofi-emoji"
            cat >"$TARGET$_h/.local/share/rofi-emoji/list.txt" <<'EMOJILIST'
😀 grinning face
😂 face with tears of joy
🙂 slight smile
😄 smiling face
😊 smiling face with smiling eyes
🤔 thinking face
🙃 upside-down face
😎 smiling face with sunglasses
🥺 pleading face
😢 crying face
😭 loudly crying face
😡 pouting face
😤 face with steam from nose
🤬 face with symbols on mouth
😴 sleeping face
🥱 yawn face
😵 dizzy face
🫠 melting face
🥰 smiling face with hearts
😘 face blowing a kiss
👍 thumbs up
👎 thumbs down
👏 clapping hands
🙌 raising hands
🤝 handshake
𝱏 folded hands
💪 flexed biceps
👀 eyes
👀 looking
🧠 brain
💡 light bulb
🔥 fire
💥 collision
🎉 party popper
🏆 trophy
🚀 rocket
🛰 satellite
💻 laptop
🖥 desktop computer
💾 floppy disk
📁 folder
📄 page facing up
📝 memo
🔑 key
🔒 lock
🔓 open lock
🔧 wrench
🔨 hammer
🛠 hammer and wrench
🐍 snake
🐛 bug
🐞 lady beetle
🦀 crab
🐙 octopus
🐬 dolphin
🦅 eagle
🦅 bird
🐱 cat face
🐶 dog face
🦁 lion
🐮 cow face
🐷 pig face
🐔 chicken
🐧 penguin
🐦 parrot
🪶 feather
🌵 cactus
🌳 deciduous tree
🌲 evergreen tree
🌿 herb
🍀 four leaf clover
🍄 mushroom
🍇 grapes
🍉 watermelon
🍋 lemon
🍎 red apple
🍌 banana
🍒 cherries
🍓 strawberry
🥕 carrot
🌽 ear of corn
🍞 bread
🍕 pizza
🍔 hamburger
🍜 steaming bowl
🍣 sushi
🍩 doughnut
🍪 cookie
🍰 shortcake
🍺 beer mug
🍵 teacup without handle
🥤 cup with straw
☕ hot beverage
🧊 ice
🌙 crescent moon
🌞 sun with face
🌈 rainbow
⛅ sun behind cloud
🌧 cloud with rain
⛈ thunder cloud and rain
❄ snowflake
💧 droplet
🌊 water wave
🌋 volcano
🗻 mount fuji
🏔 snow-capped mountain
🏖 beach with umbrella
🏝 desert island
🗺 world map
🏠 house
🏢 office building
🗼 tokyo tower
🌉 bridge at night
🚂 locomotive
🚆 train
🚌 bus
🚗 automobile
🚕 taxi
🚚 delivery truck
🚲 bicycle
🛵 motor scooter
✈ airplane
🚀 rocket launch
🚢 ship
⚓ anchor
🎯 direct hit
🎮 video game
🎵 musical note
🎸 guitar
🎹 musical keyboard
🎧 headphone
🎬 clapper board
📷 camera
📸 camera with flash
🔋 battery
🔌 electric plug
💣 bomb
🛡 shield
⚔ crossed swords
🔬 microscope
🔭 telescope
🧪 test tube
🧬 dna
📐 triangular ruler
📐 ruler
🧮 abacus
📊 bar chart
📈 chart increasing
📉 chart decreasing
🗓 spiral calendar
⏰ alarm clock
⏳ hourglass
💤 zzz
✨ sparkles
🌟 glowing star
⭐ star
💫 dizzy symbol
🏁 chequered flag
🚩 triangular flag
🏳 white flag
EMOJILIST
            cat >"$TARGET$_h/.local/bin/rofi-emoji" <<'EMOJISCRIPT'
#!/bin/sh
# rofi script mode: no argument lists the emoji, an argument is the choice.
# The emoji goes to the clipboard with wl-copy (it keeps running to serve it).
set -u
LIST="${XDG_DATA_HOME:-$HOME/.local/share}/rofi-emoji/list.txt"
if [ $# -eq 0 ]; then
    cat "$LIST"
    exit 0
fi
_emoji=$(printf '%s\n' "$1" | awk '{print $1}')
[ -n "$_emoji" ] || exit 0
printf '%s' "$_emoji" | wl-copy
EMOJISCRIPT
            chmod 755 "$TARGET$_h/.local/bin/rofi-emoji"
            # put the mode back: it was stripped because rofi refuses to start
            # when a configured mode is missing
            # no config edit: rofi silently ignores "name:command" in modes:
            # from config and then refuses to start, so the mode is passed with
            # -modi at launch time (see the charawc binding in config.lua)
            cat >"$TARGET$_h/.local/bin/emoji" <<'EMOJIWRAP'
#!/bin/sh
# open the emoji picker directly
exec "$HOME/.local/bin/rofi" -modi "emoji:$HOME/.local/bin/rofi-emoji" -show emoji
EMOJIWRAP
            chmod 755 "$TARGET$_h/.local/bin/emoji"
            tchroot "chown -R '$USER_NAME' '$_h/.local/share/rofi-emoji' '$_h/.local/bin/rofi-emoji'" || true
            info "rofi emoji mode: super+a opens rofi, the emoji tab copies to the clipboard"
        fi

    fi

    case $NOTIFIER in
        mako)
            # mako is in Chimera's main repository and is Wayland-native
            # (layer-shell, which charawc implements). It is the only notifier
            # this project supports.
            msg "mako (notifications)"
            tchroot "apk add mako" || warn "could not install mako"
            mkdir -p "$TARGET$_h/.config/mako"
            cat >"$TARGET$_h/.config/mako/config" <<'MAKO'
# written by chimera-install -- 320px wide, 1px border, 5px radius, top-right.
# mako reads include= at the point it appears and later options win, so the
# colours live ONLY in the included file: a background-color= down here would
# overwrite the wallust palette on every reload.
include=~/.config/mako/colors
font=SpaceMono Nerd Font 10
border-size=1
border-radius=5
width=320
margin=25
padding=10
anchor=top-right
default-timeout=5000
max-visible=5

[urgency=critical]
default-timeout=0
MAKO
            info "mako config written (super+... uses the same palette)"
            ;;
    esac



    if [ "$SPACEMONO" = yes ]; then
        msg "SpaceMono Nerd Font"
        # release asset from nerd-fonts (not packaged in Chimera), pinned to a
        # version so the install is reproducible. Only the four plain faces are
        # extracted: the -Mono and -Propo variants would triple the size.
        _zp="$TARGET/var/tmp/spacemono.zip"
        _ok=no
        if have fetch; then
            fetch -q -o "$_zp" "$SPACEMONO_URL" && _ok=yes
        fi
        if [ "$_ok" = no ]; then
            tchroot "curl -fsSL --max-time 180 -o /var/tmp/spacemono.zip '$SPACEMONO_URL'" && _ok=yes
        fi
        if [ "$_ok" = yes ] && [ -s "$_zp" ]; then
            tchroot "apk add unzip" >/dev/null 2>&1 || true
            tchroot "mkdir -p /usr/share/fonts/SpaceMonoNerd && unzip -o -j /var/tmp/spacemono.zip 'SpaceMonoNerdFont-*.ttf' -d /usr/share/fonts/SpaceMonoNerd" ||
                warn "could not extract the SpaceMono archive"
            tchroot "fc-cache -f >/dev/null 2>&1" || true
            rm -f "$_zp"
            info "font: /usr/share/fonts/SpaceMonoNerd (SpaceMono Nerd Font)"
        else
            warn "could not download SpaceMono Nerd Font"
        fi
    fi

    # screenshots: grim speaks wlr-screencopy, which charawc implements, and
    # slurp picks the area. ${XDG_RUNTIME_DIR:-/run/user} is not involved.
    mkdir -p "$TARGET$_h/.local/bin"
    cat >"$TARGET$_h/.local/bin/screenshot-full.sh" <<'SH'
#!/bin/sh
set -u
OUT=${1:-"$HOME/Pictures/screenshots/$(date +%Y-%m-%dT%H-%M-%S).png"}
mkdir -p "$(dirname "$OUT")"
command -v grim >/dev/null 2>&1 || { echo "grim missing" >&2; exit 1; }
if grim "$OUT"; then
    if command -v wl-copy >/dev/null 2>&1; then
        wl-copy --type image/png <"$OUT" >/dev/null 2>&1 || true
    fi
    printf '%s\n' "$OUT"
else
    exit 1
fi
SH
    chmod 755 "$TARGET$_h/.local/bin/screenshot-full.sh"
    cat >"$TARGET$_h/.local/bin/screenshot-area.sh" <<'SH'
#!/bin/sh
set -u
OUT=${1:-"$HOME/Pictures/screenshots/$(date +%Y-%m-%dT%H-%M-%S).png"}
mkdir -p "$(dirname "$OUT")"
command -v grim >/dev/null 2>&1 || { echo "grim missing" >&2; exit 1; }
command -v slurp >/dev/null 2>&1 || { echo "slurp missing" >&2; exit 1; }
geom=$(slurp) || exit 1
if grim -g "$geom" "$OUT"; then
    if command -v wl-copy >/dev/null 2>&1; then
        wl-copy --type image/png <"$OUT" >/dev/null 2>&1 || true
    fi
    printf '%s\n' "$OUT"
else
    exit 1
fi
SH
    chmod 755 "$TARGET$_h/.local/bin/screenshot-area.sh"
    # power menu (rofi + loginctl, works with elogind under dinit)
    [ "$ROFI" = yes ] && extra_file "scripts/powermenu" "$_h/.local/bin/powermenu"

    # clipboard history: wl-paste watcher starts with the session (exec_once in
    # config.lua); super+v opens rofi in custom mode with image previews.
    if [ "$CLIPHIST" = yes ]; then
        msg "cliphist (clipboard history)"
        tchroot "apk add cliphist wl-clipboard" || warn "could not install cliphist"
        extra_file "scripts/cliphist-menu" "$_h/.local/bin/cliphist-menu"
        cat >"$TARGET$_h/.local/bin/clipboard" <<'CLIPBOARD'
#!/bin/sh
exec "$HOME/.local/bin/rofi" -modi "clipboard:$HOME/.local/bin/cliphist-menu" -show clipboard -show-icons
CLIPBOARD
        chmod 755 "$TARGET$_h/.local/bin/clipboard"
        tchroot "chown -R '$USER_NAME' '$_h/.local/bin/cliphist-menu' '$_h/.local/bin/clipboard'" 2>/dev/null || true
        info "cliphist: super+v opens clipboard history with image previews"
    fi

    if [ "$MPV" = yes ]; then
        msg "mpv (GPU output + VA-API)"
        if write_mpv_config "$_h"; then
            info "mpv: $_h/.config/mpv/mpv.conf (vo=gpu, hwdec=vaapi)"
        else
            warn "could not write $_h/.config/mpv/mpv.conf"
        fi
    fi

    tchroot "chown -R '$USER_NAME' '$_h'" 2>/dev/null || true
    info "extras installed"
}

