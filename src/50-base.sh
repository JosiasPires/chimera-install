configure_base() {
    msg "Configuring hostname, timezone, keymap, locale, services"

    printf '%s\n' "$HOSTNAME_T" >"$TARGET/etc/hostname"
    cat >"$TARGET/etc/hosts" <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   $HOSTNAME_T.localdomain $HOSTNAME_T
EOF

    if [ -f "$TARGET/usr/share/zoneinfo/$TIMEZONE" ]; then
        ln -sf "/usr/share/zoneinfo/$TIMEZONE" "$TARGET/etc/localtime"
    else
        warn "unknown timezone '$TIMEZONE', keeping UTC"
        ln -sf /usr/share/zoneinfo/UTC "$TARGET/etc/localtime"
    fi
    printf 'utc\n' >"$TARGET/etc/hwclock"

    validate_xkb_target "$TARGET"
    # console keymap: console-setup uses /etc/default/keyboard
    cat >"$TARGET/etc/default/keyboard" <<EOF
# written by chimera-install
# KMAP is the console keymap; XKBLAYOUT/XKBVARIANT are the XKB names used by
# Wayland clients (charaWC exports them as XKB_DEFAULT_LAYOUT/VARIANT).
KMAP=$KEYMAP
XKBLAYOUT=$XKBLAYOUT
XKBVARIANT=$XKBVARIANT
XKBOPTIONS=
BACKSPACE=guess
EOF

    # not a Chimera config file, but booster's vconsole support reads it to
    # load the keymap before the LUKS passphrase prompt
    printf 'KEYMAP=%s\n' "$KEYMAP" >"$TARGET/etc/vconsole.conf"

    # locale: /etc/locale.conf is enough -- /usr/lib/profile.d/locale.sh reads it
    # and exports LANG plus every LC_*. A profile.d file exporting LC_ALL would
    # override any per-user or per-command locale setting.
    # booster's vconsole support reads /etc/locale.conf (together with
    # /etc/vconsole.conf) when it builds the early console setup
    printf 'LANG=%s\n' "$LOCALE" >"$TARGET/etc/locale.conf"
    cat >"$TARGET/etc/profile.d/15-editor.sh" <<EOF
# written by chimera-install
EDITOR=$EDITOR_BIN
VISUAL=$EDITOR_BIN
export EDITOR VISUAL
EOF
    if [ "$NETSTACK" = networkmanager ]; then
        mkdir -p "$TARGET/etc/NetworkManager/conf.d"
        cat >"$TARGET/etc/NetworkManager/conf.d/wifi.conf" <<EOF
# written by chimera-install
[device]
wifi.backend=$NM_WIFI
EOF
        info "NetworkManager wifi backend: $NM_WIFI"
    fi

    cat >"$TARGET/etc/profile.d/10-terminal.sh" <<EOF
# written by chimera-install
TERMINAL=${TERMINAL_EMU}
export TERMINAL
EOF

    if [ -n "$ROOT_PASS" ]; then
        # a hash that cannot be written leaves root locked out, and the rest of
        # the install used to report success anyway
        set_password root "$ROOT_PASS" || die "could not set the root password"
    fi

    if [ -n "$USER_NAME" ]; then
        tchroot "useradd -m -g users -G '$USER_GROUPS' -s '$USER_SHELL' '$USER_NAME'" ||
            warn "useradd failed (user may already exist)"
        set_password "$USER_NAME" "$USER_PASS" || die "could not set the password of $USER_NAME"
    fi

    # dinit: enabling a service means linking it into /etc/dinit.d/boot.d
    _svc_dir="$TARGET/etc/dinit.d/boot.d"
    mkdir -p "$_svc_dir"
    # syslog-ng is enabled by default and recommended: the compositor, its
    # launcher and dinit write their messages to /var/log/messages, which is
    # what makes a failed session explainable; SYSLOG=no turns it off. chrony
    # remains disabled -- the clock is not worth 7 MB of RSS. Enable it with
    # "dinitctl enable chrony".
    if [ "$SYSLOG" = yes ]; then
        enable_service syslog-ng
        info "syslog-ng enabled, logs in /var/log/messages"
    else
        info "syslog-ng left disabled (SYSLOG=no was requested; SYSLOG=yes to enable it)"
    fi
    info "chrony left disabled (dinitctl enable chrony)"
    # Nothing to disable for removable media: "devmon" on Chimera is NOT an
    # automounter, it is /usr/lib/dinit.d/early/helpers/devmon, the device
    # monitor behind early-devmon that dinit uses for device dependencies --
    # masking it would break services that wait on devices. There is no
    # automount daemon in this stack at all: thunar mounts through gvfs when
    # you click, or you mount by hand.
    info "no automount daemon: thunar mounts on click, or mount by hand"
    [ "$SSHD" = yes ] && enable_service sshd
    # elogind + turnstiled are always part of the system: they give the session
    # its seat, /run/user/<uid>, loginctl and polkit. A kiosk mode without them
    # existed once (SEAT=none) and was removed -- swc-launch can open the DRM
    # without a seat manager, but everything else that expects a session
    # (audio, screenshots, notifications, gvfs) quietly degrades.
    enable_service elogind
    if [ "$BLUETOOTH" = yes ]; then
        enable_service dbus
        enable_service bluetoothd
        info "Bluetooth enabled: bluez + bluetui (run bluetui in a terminal)"
    fi
    case $NETSTACK in
        iwd) enable_service iwd; enable_service dhcpcd ;;
        networkmanager) enable_service networkmanager ;;
    esac
    if [ "$VIRT_MANAGER" = yes ]; then
        # The libvirt package installs its modular dinit services; the
        # default NAT network is shipped autostarted. Add the login user to
        # libvirt (system qemu:///system access) and kvm (/dev/kvm). The
        # sysusers file usually creates libvirt, but do it here in case the
        # package trigger did not run in the target.
        grep -q '^libvirt:' "$TARGET/etc/group" 2>/dev/null ||
            tchroot "groupadd -r libvirt" || warn "could not create libvirt group"
        grep -q '^kvm:' "$TARGET/etc/group" 2>/dev/null ||
            tchroot "groupadd -r kvm" || warn "could not create kvm group"
        if [ -n "$USER_NAME" ]; then
            tchroot "usermod -aG libvirt '$USER_NAME'" || warn "could not add $USER_NAME to libvirt"
            tchroot "usermod -aG kvm '$USER_NAME'" || warn "could not add $USER_NAME to kvm"
        fi
        enable_service dbus
        enable_service virtqemud
        enable_service virtnetworkd
        enable_service virtstoraged
        enable_service virtnodedevd
        enable_service virtlogd
        enable_service virtlockd
        info "virt-manager/QEMU: libvirtd modular services enabled; $USER_NAME in libvirt,kvm"
    fi
    # zram is enabled as zram-device@zram0 in setup_zram; there is no `zram0`
    # service, so the old call here only produced "service not found"

    log "base configuration done"
}

