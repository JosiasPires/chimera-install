package_list() {
    _pkgs="$KERNEL"

    case $BOOTLOADER in
        grub)
            if [ "$FIRMWARE" = uefi ]; then
                _pkgs="$_pkgs grub grub-x86_64-efi efibootmgr"
            else
                _pkgs="$_pkgs grub grub-i386-pc"
            fi
            ;;
        systemd-boot)
            _pkgs="$_pkgs systemd-boot sd-tools efibootmgr"
            ;;
        uki)
            _pkgs="$_pkgs systemd-boot systemd-boot-ukify sd-tools efibootmgr"
            ;;
        efistub)
            # no bootloader at all: ukify (from systemd-boot-ukify) writes the
            # UKI and efibootmgr registers it; bootctl/gen-systemd-boot are not
            # installed, so there is nothing else to keep in sync on the ESP
            _pkgs="$_pkgs systemd-boot-ukify efibootmgr"
            ;;
    esac
    # sign_efi_files runs for every bootloader, so sbctl must be there for all
    # of them -- before this it was only installed in the uki path and the other
    # paths silently skipped Secure Boot
    [ "$SECUREBOOT" = yes ] && _pkgs="$_pkgs sbctl"

    # shell, admin tools, terminal
    _pkgs="$_pkgs bash opendoas nano $TERMINAL_EMU ${TERMINAL_EMU}-terminfo"
    [ "$STARSHIP" = yes ] && _pkgs="$_pkgs starship"
    case $FILEMANAGER in
        thunar)  _pkgs="$_pkgs thunar gvfs" ;;
        # the luciole package itself only exists in our own apk repository, so
        # it is installed by install_wayland_stack_prebuilt; here we take the
        # portal service that drives it
        luciole) : ;;
    esac
    [ "$PPD" = yes ] && _pkgs="$_pkgs power-profiles-daemon"
    # audio/brightness/media keys in config.lua: volume uses wpctl (wireplumber)
    [ "$DESKTOP" = yes ] && _pkgs="$_pkgs brightnessctl playerctl"
    [ "$DESKTOP" = yes ] && [ "$MPV" = yes ] && _pkgs="$_pkgs mpv"
    [ "$PIPEMIXER" = yes ] && _pkgs="$_pkgs pipemixer"
    [ "$BLUETOOTH" = yes ] && _pkgs="$_pkgs bluez bluetui"
    # libstdc++/libgcc runtime for the musl Node and Electron binaries (Hermes
    # Agent, etc.); both packages are Chimera's own, not Alpine's.
    [ "$STDCXX" = yes ] && _pkgs="$_pkgs gcc-stdc++-libs libgcc-chimera"
    [ "$IMPALA" = yes ] && _pkgs="$_pkgs impala"
    [ "$VIRT_MANAGER" = yes ] && _pkgs="$_pkgs virt-manager qemu qemu-system-x86_64 libvirt"
    [ "$BROWSER" = librewolf ] && _pkgs="$_pkgs librewolf"
    [ "$WLR_RANDR" = yes ] && _pkgs="$_pkgs wlr-randr"
    [ "$PORTALS" = yes ] && _pkgs="$_pkgs xdg-desktop-portal xdg-desktop-portal-gtk"
    [ "$WIREGUARD" = yes ] && _pkgs="$_pkgs wireguard-tools wireguard-tools-wg-quick nftables openresolv"
    [ "$FASTFETCH" = yes ] && _pkgs="$_pkgs fastfetch"
    # the wallpaper is not a package any more: charawc draws it
    # syslog-ng is enabled by default in configure_base; chrony stays off by
    # default (one "dinitctl enable chrony" away) since the clock syncs at boot.
    _pkgs="$_pkgs syslog-ng chrony"
    # the dinit service is its own package: without openssh-dinit, `openssh`
    # lands but nothing on the boot target starts it, and the enable step below
    # links a path that does not exist
    [ "$SSHD" = yes ] && _pkgs="$_pkgs openssh openssh-dinit"
    # cports Usage.md: cbuild needs python3, apk-tools, git and bwrap, and the
    case $EDITOR_BIN in
        nano) : ;;
        *) _pkgs="$_pkgs $EDITOR_BIN" ;;
    esac
    if [ "$NETSTACK" = networkmanager ] && [ "$NM_WIFI" = wpa_supplicant ]; then
        _pkgs="$_pkgs wpa_supplicant"
    fi
    [ "$FDE" = yes ] && _pkgs="$_pkgs cryptsetup cryptsetup-scripts"
    [ "$ZRAM" = yes ] && _pkgs="$_pkgs util-linux-zramctl"

    case $NETSTACK in
        iwd) _pkgs="$_pkgs iwd iwd-dinit dhcpcd" ;;
        networkmanager) _pkgs="$_pkgs networkmanager networkmanager-dinit" ;;
    esac

    _pkgs="$_pkgs dialog curl git"

    [ -n "$EXTRA_PKGS" ] && _pkgs="$_pkgs $EXTRA_PKGS"
    for p in $_pkgs; do printf '%s\n' "$p"; done | sort -u | tr '\n' ' '
}

install_packages() {
    msg "Installing packages into the target"
    _list=$(package_list)
    [ -n "$(printf '%s' "$_list" | tr -d ' \n')" ] || die "package list is empty (bug)"
    info "packages: $_list"
    tchroot "apk update" || die "apk update failed inside the target"

    # One transaction instead of ~30 invocations: every `apk add` re-reads the
    # index over the network, and a single stalled mirror connection used to
    # hang the installer for tens of minutes (apk 2.x has no fetch timeout).
    # So: bounded attempts, each under `timeout` when the target has it. apk
    # keeps downloaded packages cached, so a retry resumes almost instantly.
    _have_timeout=no
    tchroot "command -v timeout >/dev/null 2>&1" && _have_timeout=yes
    _ok=no
    _try=0
    _quiet_once=""
    while [ "$_try" -lt 4 ] && [ "$_ok" = no ]; do
        _try=$((_try + 1))
        # apk resolves and downloads the whole transaction before it prints a
        # single line, and that download is what dominates a desktop install
        if [ "$_try" = 1 ] && [ -z "$_quiet_once" ]; then
            info "apk is downloading the packages: the first line appears only when the download is done"
            _quiet_once=1
        fi
        info "apk add (attempt $_try)"
        # keep apk's stderr: a single name that does not exist makes apk refuse
        # the whole transaction, and the message names it. Retrying the same
        # list three times (what this did before) can never succeed.
        # streamed: the user sees apk name each package as it lands
        echo "--- apk add (attempt $_try) ---"
        if [ "$_have_timeout" = yes ]; then
            tchroot_stream "timeout ${APK_TIMEOUT:-900} apk add $_list" && _ok=yes
        else
            tchroot_stream "apk add $_list" && _ok=yes
        fi
        [ "$_ok" = yes ] && break

        _bad=$(tail -120 "$LOG" 2>/dev/null |
               sed -n 's/^  \([^ ]*\) (no such package).*/\1/p' |
               sort -u | tr '\n' ' ')
        if [ -z "$_bad" ]; then
            warn "apk add attempt $_try failed; retrying"
            continue
        fi
        warn "dropping names that are not in the repository: $_bad"
        for _p in $_bad; do
            case $_p in
                "$KERNEL"|grub*|systemd-boot*|cryptsetup*|mksh|iwd*|dinit*|bash|dinit-user-spawn)
                    die "essential package '$_p' does not exist in the repository" ;;
            esac
            _list=$(printf '%s\n' $_list | grep -vx "$_p" | tr '\n' ' ')
        done
    done
    # report what is missing, and abort only for packages the boot needs
    for _p in $_list; do
        tchroot "apk info -e '$_p' >/dev/null 2>&1" && continue
        warn "could not install '$_p'"
        case $_p in
            "$KERNEL"|grub*|systemd-boot*|cryptsetup*|mksh|iwd*|dinit*)
                die "essential package '$_p' could not be installed" ;;
        esac
    done

    # With booster, initramfs-tools only produces a duplicate 64 MiB image that
    # nothing boots (the installer names the booster image identically and hooks
    # kernel.d itself). Dropping it also drops the -initramfs-tools subpackages.
    if [ "$DROP_INITRAMFS_TOOLS" = yes ] && [ "$INITRAMFS" = booster ]; then
        msg "Removing initramfs-tools (booster replaces it)"
        tchroot "apk del initramfs-tools cryptsetup-scripts-initramfs-tools kmod-initramfs-tools udev-initramfs-tools" ||
            warn "could not remove initramfs-tools"
    fi
}

enable_service() {
    _s=$1
    # dinit instance services are named base-name@argument; the description
    # file is the base name, so look that up
    _base=${_s%%@*}
    _f=""
    for _cand in "$TARGET/etc/dinit.d/$_base" "$TARGET/usr/lib/dinit.d/$_base"; do
        [ -e "$_cand" ] && _f=$_cand
    done
    [ -n "$_f" ] || { warn "service $_s not found, skipping"; return 0; }
    # dinitctl --offline enable writes the relative link and validates that the
    # service actually resolves; the manual symlink silently created links to
    # names that did not exist
    if tchroot "dinitctl --offline enable '$_s'" >/dev/null 2>&1; then
        info "service enabled: $_s"
        return 0
    fi
    # link the file that was actually found. The link lives inside the installed
    # system, so it must be relative to /etc/dinit.d/boot.d: pointing it at
    # "$_f" (which starts with $TARGET) produced a target-side link to
    # /mnt/target/usr/..., and `[ -e ]` on the host followed it and passed.
    case $_f in
        "$TARGET"/etc/dinit.d/*) _lnk="../${_f##*/}" ;;
        *) _lnk="../../../usr/lib/dinit.d/${_f##*/}" ;;
    esac
    if ln -sf "$_lnk" "$TARGET/etc/dinit.d/boot.d/$_s" 2>/dev/null &&
        [ -e "$TARGET/etc/dinit.d/boot.d/$_s" ]; then
        info "service enabled: $_s (manual symlink)"
    else
        warn "could not enable $_s"
        return 1
    fi
}

# Translate the console KEYMAP name into the XKB layout/variant that
# libxkbcommon (charaWC's neuswc keyboard, foot, GTK and Qt clients) reads from
# XKB_DEFAULT_LAYOUT / XKB_DEFAULT_VARIANT.  Console and XKB names are not the
# same namespace; the wizard's XKB layout/variant answers override this.
keymap_xkb_defaults() {
    case $KEYMAP in
        br-abnt2)     printf 'br abnt2\n' ;;
        br-latin1-us) printf 'br nativo-us\n' ;;
        us)           printf 'us \n' ;;
        us-intl)      printf 'us intl\n' ;;
        uk)           printf 'gb \n' ;;
        de)           printf 'de \n' ;;
        fr)           printf 'fr \n' ;;
        es)           printf 'es \n' ;;
        it)           printf 'it \n' ;;
        pt-latin1)    printf 'pt \n' ;;
        colemak/en-latin9) printf 'us colemak\n' ;;
        *)            printf 'us \n' ;;
    esac
}

# libxkbcommon rejects the whole keymap when a variant does not exist for the
# layout (for example us(us)); validate against xkeyboard-config when present.
# The live image can lack xkeyboard-config (or its symbols tree) while the
# target will have it, so missing files mean "cannot validate", not "invalid":
# never clear a variant chosen in the wizard because the live data is absent.
validate_xkb_target() {
    _xroot=$1
    _xdir="$_xroot/usr/share/X11/xkb/symbols"
    [ -d "$_xdir" ] || return 0
    case $XKBLAYOUT in
        ''|*,*) return 0 ;;
    esac
    # No symbols file for this layout here: nothing to validate against.
    # Leave XKBLAYOUT/XKBVARIANT untouched instead of falling back to us,
    # which used to drop e.g. us(colemak) while running from the live ISO.
    [ -f "$_xdir/$XKBLAYOUT" ] || return 0
    case $XKBVARIANT in
        ''|*[!a-zA-Z0-9_]*) return 0 ;;
    esac
    if ! grep -qE "^[[:space:]]*xkb_symbols[[:space:]]+\"$XKBVARIANT\"" "$_xdir/$XKBLAYOUT"; then
        warn "XKB variant '$XKBVARIANT' does not exist for layout '$XKBLAYOUT'; using the plain layout"
        XKBVARIANT=""
    fi
}

