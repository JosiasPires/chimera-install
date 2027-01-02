setup_serial_getty() {
    kernel_cmdline | grep -q 'ttyS0' || return 0
    msg "Serial console getty"
    mkdir -p "$TARGET/etc/dinit.d"
    cat >"$TARGET/etc/dinit.d/agetty-serial" <<'AGSER'
# written by chimera-install: serial getty, so a headless machine is reachable
type = process
command = /usr/bin/agetty --noclear ttyS0 115200 vt100
depends-on = local.target
before = login.target
restart = true
AGSER
    ln -sf /etc/dinit.d/agetty-serial "$TARGET/etc/dinit.d/boot.d/agetty-serial"
    info "serial getty on ttyS0"
}

# FDE + autologin: no display manager, getty logs the user in on tty1 and the
# shell starts the compositor. Autologin is only allowed with FDE=yes: without
# disk encryption it would give anyone at the keyboard a logged-in desktop.
setup_autologin() {
    [ "$AUTOLOGIN" = yes ] && [ "$FDE" = yes ] && [ -n "$USER_NAME" ] || return 0
    msg "Configuring autologin on tty1"
    mkdir -p "$TARGET/etc/dinit.d"
    # /etc/dinit.d shadows /usr/lib/dinit.d, so this replaces the default agetty
    cat >"$TARGET/etc/dinit.d/agetty" <<EOF
# written by chimera-install: log $USER_NAME in on the first console
type = process
command = /usr/bin/agetty --autologin $USER_NAME --noclear tty1 linux
depends-on = local.target
before = login.target
restart = true
EOF
    # writing the unit is not enough: dinit only starts what boot depends on, so
    # without this symlink tty1 has no getty at all and the "autologin" never
    # happens (a machine with no display ends up with no way to log in)
    ln -sf /etc/dinit.d/agetty "$TARGET/etc/dinit.d/boot.d/agetty"
    info "agetty autologin for $USER_NAME on tty1 (enabled in boot.d)"

    # Chimera starts an agetty only for the *active* console, so tty2..tty6 have
    # none: switching to them shows a bare cursor. On a machine whose only
    # session is a compositor that cannot start, that leaves no way in at all.
    _tty=2
    while [ "$_tty" -le 6 ]; do
        cat >"$TARGET/etc/dinit.d/agetty-tty$_tty" <<EOF
# written by chimera-install: plain login on tty$_tty
type = process
command = /usr/bin/agetty --noclear tty$_tty linux
depends-on = local.target
before = login.target
restart = true
EOF
        ln -sf "/etc/dinit.d/agetty-tty$_tty" "$TARGET/etc/dinit.d/boot.d/agetty-tty$_tty"
        _tty=$((_tty + 1))
    done
    info "login prompts on tty2-tty6"

    # the serial getty is setup_serial_getty's job: it depends on
    # GRUB_SERIAL=yes alone, not on autologin

    # charawc needs a DRM device; without one it dies with "Could not
    # determine render node path" and the tty1 autologin loops (getty restarts
    # the session each time it exits). Warn instead of shipping a desktop that
    # cannot start.
    if [ -n "$(find /dev/dri -name 'renderD*' 2>/dev/null | head -1)" ]; then
        info "DRM render node found"
    else
        warn "no /dev/dri/card* on this machine: charawc cannot start (it needs a DRM device)"
    fi
}

# fastfetch with the Glenda (Plan 9 bunny) ASCII art, taken from
# https://git.sr.ht/~fkinos/rfetch.sh
install_fastfetch() {
    [ "$FASTFETCH" = yes ] || return 0
    msg "Installing the fastfetch config (Glenda logo)"

    mkdir -p "$TARGET/etc/fastfetch"
    cat >"$TARGET/etc/fastfetch/glenda.txt" <<'GLENDA'
    (\(
   j". ..
   (  . .)
   |   ° ¡
   ¿     ;
   c?".UJ
GLENDA

    _cfg='{
  "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "file",
    "source": "/etc/fastfetch/glenda.txt",
    "width": 24,
    "padding": { "top": 1, "left": 2, "right": 4 }
  },
  "display": { "separator": "  " },
  "modules": [
    "title",
    "separator",
    "os",
    "kernel",
    "uptime",
    "packages",
    "shell",
    "wm",
    "term",
    "cpu",
    "gpu",
    "memory",
    "swap",
    "disk",
    "localip",
    "break",
    "colors"
  ]
}'

    # per-user config (what fastfetch reads first), plus one for root
    for _h in "/root" ${USER_NAME:+"$(tchroot_out "eval echo ~$USER_NAME" | tr -d '\r')"}; do
        [ -n "$_h" ] || continue
        mkdir -p "$TARGET$_h/.config/fastfetch"
        printf '%s\n' "$_cfg" >"$TARGET$_h/.config/fastfetch/config.jsonc"
        [ -n "$USER_NAME" ] && [ "$_h" != /root ] &&
            tchroot "chown -R '$USER_NAME' '$_h/.config/fastfetch'" 2>/dev/null || true
    done
    # system-wide fallback for any other account
    mkdir -p "$TARGET/etc/fastfetch"
    printf '%s\n' "$_cfg" >"$TARGET/etc/fastfetch/config.jsonc"
    info "fastfetch: ~/.config/fastfetch/config.jsonc + /etc/fastfetch/glenda.txt"
}

# Optional extras. Everything that is not in the Chimera repositories is built
# from git; the cports templates for the same programs live in cports/ so the
# packages can also be built and published reproducibly (see cports/README.md).
