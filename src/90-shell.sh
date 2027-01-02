# wallpaper: fetched at install time so the target does not need a browser
# bash + ble.sh + starship
install_shell_extras() {
    if [ "$BLE" = yes ]; then
        msg "Installing ble.sh"
        # `gmake install` is how upstream ships it, and neither gmake nor gawk
        # is in the base system: gmake was missing first ("gmake: not found"),
        # then gawk ("Sorry, gawk could not be found"), and both times the
        # loader stayed missing. Install both build prerequisites explicitly.
        tchroot "apk info -e gmake >/dev/null 2>&1 || apk add gmake" >/dev/null 2>&1 ||
            warn "could not install gmake for ble.sh"
        tchroot "apk info -e gawk >/dev/null 2>&1 || apk add gawk" >/dev/null 2>&1 ||
            warn "could not install gawk for ble.sh"
        # /usr/local/src is created by install_extras, which runs later: without
        # this mkdir the clone failed and ble.sh was silently never installed
        tchroot "mkdir -p /usr/local/src"
        tchroot "cd /usr/local/src && rm -rf ble.sh && git clone --depth 1 --recursive https://github.com/akinomyoga/ble.sh" ||
            warn "could not clone ble.sh"
        tchroot "cd /usr/local/src/ble.sh && gmake install PREFIX=/usr" ||
            warn "ble.sh install failed"
        # the loader is what .bashrc sources; upstream's install target has been
        # unreliable, so report the actual state instead of assuming success
        if [ -f "$TARGET/usr/share/blesh/ble.sh" ]; then
            info "ble.sh installed at /usr/share/blesh/ble.sh"
        else
            warn "ble.sh loader missing (/usr/share/blesh/ble.sh); the prompt stays plain"
        fi
        rm -rf "$TARGET/usr/local/src/ble.sh" 2>/dev/null
    fi

    _h=""
    if [ -n "$USER_NAME" ]; then
        _h=$(tchroot_out "eval echo ~$USER_NAME" | tr -d '\r')
    fi
    [ -n "$_h" ] || _h=/root

    if [ "$STARSHIP" = yes ]; then
        mkdir -p "$TARGET$_h/.config"
        cat >"$TARGET$_h/.config/starship.toml" <<'STARS'
# written by chimera-install
format = """
$username$hostname$directory$git_branch$git_status$cmd_duration
$character"""
[character]
success_symbol = "[❯](bold green)"
error_symbol = "[❯](bold red)"
STARS
    fi

    cat >"$TARGET$_h/.blerc" <<'BLERC'
# ble.sh tweaks (same idea as the reference dotfiles, but minimal)
bleopt complete_auto_history=1
bleopt highlight_syntax=1
ble-bind -m emacs -f 'C-h' 'kill-region-or kill-backward-uword'
BLERC

    cat >"$TARGET$_h/.bashrc" <<'BASHRC'
# written by chimera-install
[[ $- != *i* ]] && return

# ble.sh: line editor with syntax highlighting and autosuggestions
if [ -f /usr/share/blesh/ble.sh ]; then
    . /usr/share/blesh/ble.sh --noattach
    bleopt complete_auto_history=1
    bleopt highlight_syntax=1
fi

# starship must be initialized before ble-attach: ble.sh 0.4 only picks up
# the blehook PRECMD registration when it is already installed at attach time.
# With ble-attach first, foot's shells showed the plain bash prompt instead.
command -v starship >/dev/null 2>&1 && eval "$(starship init bash)"

if [ -f /usr/share/blesh/ble.sh ]; then
    ble-attach
fi

alias ls='ls --color=auto'
alias ll='ls -lah'
alias grep='grep --color=auto'

BASHRC

    # autologin on tty1 jumps straight into the compositor. Same rule as
    # setup_autologin: only with FDE=yes, otherwise an unencrypted disk would
    # give anyone at the keyboard a logged-in desktop with no password prompt.
    if [ "$AUTOLOGIN" = yes ] && [ "$FDE" = yes ]; then
        cat >"$TARGET$_h/.bash_profile" <<'BASHP'
# written by chimera-install: no display manager, start the compositor on tty1
[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"
if [ "$(tty)" = /dev/tty1 ] && [ -z "${WAYLAND_DISPLAY:-}" ] && [ -x "$HOME/start-charawc.sh" ]; then
    # NOT exec: if the compositor cannot start, exec ends the shell, the getty
    # starts a new session and it loops -- with the reason scrolling away faster
    # than anyone can read it. Running it in place leaves a shell on tty1.
    "$HOME/start-charawc.sh"
fi
BASHP
        chmod 644 "$TARGET$_h/.bash_profile"
    fi
    tchroot "chown -R '$USER_NAME' '$_h'" 2>/dev/null || true
    info "shell config written to $_h/.bashrc"
}

# A getty on the serial console. This ran inside setup_autologin and therefore
# only when autologin was on and USER_NAME was set: a GRUB_SERIAL=yes install
# with autologin off (or a root-only install) had console=ttyS0 on the cmdline
# and no getty behind it. It is its own step because it depends on GRUB_SERIAL
# alone.
