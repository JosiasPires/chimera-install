wizard() {
    if [ -n "$ANSWERS" ]; then
        [ -n "$DISK" ] || die "DISK is required in the answer file"
        [ -b "$DISK" ] || die "not a block device: $DISK"
        [ -n "$ROOT_PASS" ] || die "ROOT_PASS is required in the answer file"
        if [ "$FDE" = yes ] && [ -z "$FDE_PASS" ]; then
            die "FDE=yes requires FDE_PASS in the answer file"
        fi
        if [ "$FIRMWARE" = auto ]; then
            if [ "$UEFI_BOOT" = 1 ]; then FIRMWARE=uefi; else FIRMWARE=bios; fi
        fi
        case $FIRMWARE in uefi|bios) ;; *) die "FIRMWARE must be uefi or bios" ;; esac
        case $BOOTLOADER in grub|systemd-boot|uki|efistub) ;;
            *) die "BOOTLOADER must be efistub, uki, systemd-boot or grub" ;; esac
        if [ "$BOOTLOADER" != grub ] && [ "$FIRMWARE" = bios ]; then
            # efistub/uki/systemd-boot have no BIOS path. The wizard switches the
            # layout to UEFI in this case; an answer file gets the same treatment
            # instead of a fatal error, so "FIRMWARE=bios" alone still works.
            warn "$BOOTLOADER needs UEFI; switching the layout to UEFI"
            FIRMWARE=uefi
        fi
        case $FILEMANAGER in
            none|thunar) ;;
            luciole)
                # luciole is not in Chimera's repositories: only our prebuilt
                # overlay (or a manual cports build) can supply it
                [ "$DESKTOP" = yes ] || warn "luciole needs the wayland stack; the file manager option will be ignored"
                ;;
            *) die "FILEMANAGER must be none, thunar or luciole" ;;
        esac
        return 0
    fi

    DISK_LIST=$(list_disks)
    [ -n "$DISK_LIST" ] || die "no usable disk found (need >= 4 GiB)"

    if [ -z "$DISK" ]; then
        # one argv per item: "$DISK_LIST" unquoted split "/dev/vda|25 GiB, virtio
        # disk" into three arguments and dialog rendered three bogus rows
        set --
        _first=""
        while IFS= read -r _line; do
            [ -n "$_line" ] || continue
            [ -n "$_first" ] || _first=${_line%%|*}
            set -- "$@" "$_line"
        done <<EOF
$DISK_LIST
EOF
        menu "Target disk" "Select the disk that will be COMPLETELY ERASED:" "$_first" "$@"
        DISK=$MENU_RESULT
    fi
    [ -b "$DISK" ] || die "not a block device: $DISK"

    if [ "$FIRMWARE" = auto ]; then
        if [ "$UEFI_BOOT" = 1 ]; then
            FIRMWARE=uefi
        else
            warn "the live system was booted in BIOS mode"
            menu "Firmware" "How should the installed system boot?" uefi \
                "uefi|UEFI (recommended, an ESP is created)" \
                "bios|BIOS/CSM (boot sector, no ESP)"
            FIRMWARE=$MENU_RESULT
        fi
    fi

    menu "Bootloader" "Which boot path do you want?" "$BOOTLOADER" \
        "efistub|UKI on the ESP, loaded directly by the firmware (no bootloader; fully encrypted root)" \
        "uki|UKI + systemd-boot: a bootloader menu picks between UKIs" \
        "systemd-boot|systemd-boot + kernel/initramfs entries (UEFI)" \
        "grub|GRUB (UEFI or BIOS, most compatible)"
    BOOTLOADER=$MENU_RESULT
    if [ "$BOOTLOADER" != grub ] && [ "$FIRMWARE" != uefi ]; then
        warn "that option needs UEFI; switching the layout to UEFI"
        FIRMWARE=uefi
    fi

    if [ "$BOOTLOADER" = uki ] || [ "$BOOTLOADER" = efistub ]; then
        SECUREBOOT=no
        yesno "Sign the boot files with sbctl (Secure Boot)?" no && SECUREBOOT=yes
        if [ "$SECUREBOOT" = yes ]; then
            menu "sbctl enrollment" \
                "Enroll Microsoft's certificates as well when enrolling keys?" yes \
                "yes|with Microsoft certs (recommended: option ROMs, GPU firmware, shim chains keep working)" \
                "no|only your own keys (stricter, can break GPU/option ROM loading)"
            [ "$MENU_RESULT" = yes ] && SBCTL_MS=yes || SBCTL_MS=no
        fi
    fi

    # no disk swap partition: zram is the swap, and it is on unless refused
    SWAP_SIZE=0
    yesno "zram as the only swap (compressed RAM, swappiness 100)?" yes && {
        ZRAM=yes
        ask ZRAM_FRAC "zram size as a fraction of RAM (4 = ram/4)" "$ZRAM_FRAC"
    } || ZRAM=no

    if yesno "Encrypt the root partition with LUKS2 (full disk encryption)?" yes; then
        FDE=yes
        ask_secret FDE_PASS "LUKS passphrase"
    else
        FDE=no
    fi

    menu "Kernel" "Which kernel package?" "$KERNEL" \
        "linux-stable|latest stable kernel" \
        "linux-lts|long term support kernel"
    KERNEL=$MENU_RESULT

    menu "Initramfs" "Which initramfs generator?" "$INITRAMFS" \
        "booster|booster (small, fast, LUKS aware; prebuilt when available)" \
        "initramfs-tools|Chimera default (safe fallback)"
    INITRAMFS=$MENU_RESULT
    DROP_INITRAMFS_TOOLS=no
    BOOT_FALLBACK=yes
    if [ "$INITRAMFS" = booster ]; then
        # booster offers no fallback of its own: if the image it built cannot
        # boot, the only way back in is another initramfs. initramfs-tools costs
        # one extra image per kernel (~64 MiB) and an extra menu entry.
        if yesno "Keep an initramfs-tools boot entry as a rescue path (~64 MiB/kernel)?" yes; then
            BOOT_FALLBACK=yes
        else
            BOOT_FALLBACK=no
            if yesno "Remove initramfs-tools entirely (booster becomes the only initramfs)?" no; then
                DROP_INITRAMFS_TOOLS=yes
            fi
        fi
    fi

    ask HOSTNAME_T "Hostname" "$HOSTNAME_T"
    menu "Timezone" "Region and city for the system clock" "$TIMEZONE" \
        "America/Sao_Paulo|Brasilia time (Sao Paulo)" \
        "America/Bahia|Brasilia time, no DST (Salvador)" \
        "America/Fortaleza|Brasilia time, no DST (Fortaleza)" \
        "America/Manaus|Amazon time (Manaus)" \
        "America/Belem|Amazon time, no DST (Belem)" \
        "America/Rio_Branco|Acre time (Rio Branco)" \
        "America/Noronha|Fernando de Noronha" \
        "Europe/Lisbon|Lisbon" \
        "Europe/Berlin|Berlin" \
        "UTC|UTC" \
        "other|type a zoneinfo name"
    if [ "$MENU_RESULT" = other ]; then
        ask TIMEZONE "Timezone (zoneinfo name)" "$TIMEZONE"
    else
        TIMEZONE=$MENU_RESULT
    fi
    menu "Keymap" "Console keyboard layout" "$KEYMAP" \
        "br-abnt2|Portuguese (Brazil, ABNT2)" \
        "br-latin1-us|Portuguese (Brazil, US layout)" \
        "us|English (US)" \
        "us-intl|English (US, international)" \
        "uk|English (UK)" \
        "de|German" \
        "fr|French (AZERTY)" \
        "es|Spanish" \
        "it|Italian" \
        "pt-latin1|Portuguese" \
        "other|type a keymap name"
    if [ "$MENU_RESULT" = other ]; then
        ask KEYMAP "Console keymap (see /usr/share/keymaps)" "$KEYMAP"
    else
        KEYMAP=$MENU_RESULT
    fi
    _xkb=$(keymap_xkb_defaults)
    _xl=${_xkb%% *}; _xv=${_xkb#* }
    menu "XKB layout" "Wayland/XKB keyboard layout (charaWC, foot, clients)" "${XKBLAYOUT:-$_xl}" \
        "us|English (US)" \
        "br|Portuguese (Brazil)" \
        "gb|English (UK)" \
        "de|German" \
        "fr|French (AZERTY)" \
        "es|Spanish" \
        "it|Italian" \
        "pt|Portuguese" \
        "other|type an XKB layout name"
    if [ "$MENU_RESULT" = other ]; then
        ask XKBLAYOUT "XKB layout name (e.g. us, br, gb)" "${XKBLAYOUT:-$_xl}"
    else
        XKBLAYOUT=$MENU_RESULT
    fi
    ask XKBVARIANT "XKB variant (e.g. abnt2, intl, colemak; empty = none)" "${XKBVARIANT:-$_xv}" yes
    menu "Locale" "Locale for the shell environment" "$LOCALE" \
        "C.UTF-8|C, UTF-8, minimal (recommended for musl)" \
        "en_US.UTF-8|English (US)" \
        "en_GB.UTF-8|English (UK)" \
        "pt_BR.UTF-8|Portugues (Brasil)" \
        "pt_PT.UTF-8|Portugues (Portugal)" \
        "es_ES.UTF-8|Espanol (Espana)" \
        "fr_FR.UTF-8|Francais (France)" \
        "de_DE.UTF-8|Deutsch (Deutschland)" \
        "it_IT.UTF-8|Italiano (Italia)" \
        "other|type it yourself"
    if [ "$MENU_RESULT" = other ]; then
        ask LOCALE "Locale" "$LOCALE"
    else
        LOCALE=$MENU_RESULT
    fi

    ask_secret ROOT_PASS "root password"

    if yesno "Create an unprivileged user?" yes; then
        ask USER_NAME "User name" ""
        ask_secret USER_PASS "User password"
        ask USER_GROUPS "Supplementary groups" "$USER_GROUPS"
    else
        USER_NAME=""
        USER_PASS=""
    fi

    menu "Network" "Network stack for the installed system" "$NETSTACK" \
        "iwd|iwd + dhcpcd (recommended, minimal)" \
        "networkmanager|NetworkManager + nmtui" \
        "none|no networking service"
    NETSTACK=$MENU_RESULT

    # The serial console is a debug/headless feature: it adds console=ttyS0 to
    # the cmdline and a getty on the port. A desktop with a screen does not need
    # it, and the question only invited people to say yes to something they would
    # never use, so it is answer-file only now (GRUB_SERIAL=yes).

    # nothing is compiled here: the three packages are published by this
    # project's CI, so the question is install-or-not, not build-or-not
    if yesno "Install the charaWC desktop (charawc, neuswc, neuwld) from this project's package repository?" "$DESKTOP"; then
        DESKTOP=yes
    else
        DESKTOP=no
    fi

    # Two-phase exists for one reason: cbuild refuses to run as root, so a
    # desktop built from source has to finish after the first boot. Nothing is
    # built here any more, so the question is gone; TWO_PHASE=yes still works
    # from an answer file for the paths that do compile something.

    if yesno "Install fastfetch with a customised Glenda ASCII logo?" "$FASTFETCH"; then
        FASTFETCH=yes
    else
        FASTFETCH=no
    fi

    msg "Shell: bash, with ble.sh (line editor) and starship (prompt)"
    yesno "Install ble.sh (bash line editor)?" "$BLE" && BLE=yes || BLE=no
    yesno "Install starship (prompt)?" "$STARSHIP" && STARSHIP=yes || STARSHIP=no
    yesno "Install pipemixer (TUI volume control for PipeWire)?" "$PIPEMIXER" && PIPEMIXER=yes || PIPEMIXER=no
    yesno "libstdc++/libgcc runtime for Node and prebuilt apps (recommended)?" "$STDCXX" && STDCXX=yes || STDCXX=no

    menu "File manager" "Install a graphical file manager?" "$FILEMANAGER" \
        "thunar|Thunar (GTK3, X11 stack)" \
        "luciole|Luciole (Wayland, GLES; also the portal file picker)" \
        "none|none"
    FILEMANAGER=$MENU_RESULT

    if ! yesno "Download a default wallpaper?" "$WALLPAPER"; then
        WALLPAPER=no
    fi


    if [ "$DESKTOP" = yes ]; then
        menu "charaWC driver" "Which DRM backend should charaWC use?" "$CHARAWC_DRIVER" \
            "gbm|gbm — Mesa EGL (AMD, Intel, NVIDIA; first in the driver order)" \
            "amdgpu|amdgpu — 2D SDMA 4.x backend (compute GFX9 on Renoir/gfx90c)" \
            "dumb|dumb — software fallback (slow, no GPU acceleration)"
        CHARAWC_DRIVER=$MENU_RESULT
        msg "Extra tools (every one is optional)"
        yesno "rofi (application menu, super+a)?" "$ROFI" && ROFI=yes || ROFI=no
        menu "Notifications" "Which notification daemon?" "$NOTIFIER" \
            "mako|mako (Wayland-native, layer-shell, 112 KiB)" \
            "none|none"
        NOTIFIER=$MENU_RESULT
        yesno "SpaceMono Nerd Font? (release asset from nerd-fonts)" "$SPACEMONO" && SPACEMONO=yes || SPACEMONO=no
        [ "$ROFI" = yes ] && { yesno "rofi emoji picker? (needs wl-clipboard)" "$ROFI_EMOJI" && ROFI_EMOJI=yes || ROFI_EMOJI=no; }
        [ "$ROFI" = yes ] && { yesno "clipboard history on super+v? (cliphist; needs wl-clipboard)" "$CLIPHIST" && CLIPHIST=yes || CLIPHIST=no; }
        menu "Browser" "Which browser for super+f?" none \
            "none|no browser" \
            "librewolf|librewolf (Firefox fork, in Chimera's user repository)"
        BROWSER=$MENU_RESULT
        yesno "power-profiles-daemon (power/balanced/performance)?" "$PPD" && PPD=yes || PPD=no
        yesno "mpv (video player with GPU output and VA-API hardware decoding)?" "$MPV" && MPV=yes || MPV=no
        yesno "Bluetooth (bluez + bluetui TUI)?" "$BLUETOOTH" && BLUETOOTH=yes || BLUETOOTH=no
        # charawc speaks wlr-output-management, so wlr-randr changes the mode at
        # runtime; this only pins a mode for the boot itself
        _conns=$(ls /sys/class/drm 2>/dev/null | sed -n 's/^card[0-9]*-//p' | tr '\n' ' ')
        ask SCREEN_MODE "Screen mode (empty = the monitor's preferred).\nConnectors here: ${_conns:-none}\nFormat: CONNECTOR:WxH[@Hz], e.g. HDMI-A-1:1920x1080@60" "" yes
        if yesno "screen lock on super+l? (swaylock; hyprlock is not packaged)" \
                "$([ "$LOCKER" = swaylock ] && echo yes || echo no)"; then
            LOCKER=swaylock
        else
            LOCKER=none
        fi
        if yesno "screenshots on super+p and Print? (grim + slurp)" \
                "$([ "$SCREENSHOT" = grim ] && echo yes || echo no)"; then
            SCREENSHOT=grim
        else
            SCREENSHOT=none
        fi
        yesno "xdg-desktop-portal + gtk backend (file pickers, print dialogs)?" "$PORTALS" && PORTALS=yes || PORTALS=no
    fi

    msg "Services"
    yesno "sshd (remote login)?" "$SSHD" && SSHD=yes || SSHD=no
    yesno "syslog-ng (write /var/log/messages; recommended)?" "$SYSLOG" && SYSLOG=yes || SYSLOG=no
    yesno "wireguard-tools + wg-quick + nftables + openresolv (VPN client)?" "$WIREGUARD" && WIREGUARD=yes || WIREGUARD=no
    yesno "impala (TUI Wi-Fi manager for iwd)?" "$IMPALA" && IMPALA=yes || IMPALA=no
    yesno "virt-manager + QEMU/KVM (virtual machines)?" "$VIRT_MANAGER" && VIRT_MANAGER=yes || VIRT_MANAGER=no
    if [ "$NETSTACK" = networkmanager ]; then
        menu "NetworkManager wifi" "Which wifi backend for NetworkManager?" "$NM_WIFI" \
            "iwd|iwd" \
            "wpa_supplicant|wpa_supplicant"
        NM_WIFI=$MENU_RESULT
    fi
    ask EDITOR_BIN "Default editor" "$EDITOR_BIN"
}

# Everything an answer file (or a menu answered by hand) can get wrong is
# checked here, once, before the plan is shown and long before a disk is
# wiped. An unknown boolean used to behave as "not yes" and quietly switch a
# feature off (FDE=Yes, ZRAM=YES); a non-numeric ZRAM_FRAC aborted the
# arithmetic in the middle of the install, after the wipe. Combinations that
# the code does not implement (Secure Boot with GRUB, two-phase with UKI) are
# refused instead of silently doing nothing.
validate_config() {
    _bv=""
    for _v in FDE ZRAM SECUREBOOT DESKTOP AUTOLOGIN FASTFETCH BLE STARSHIP \
              ROFI SPACEMONO ROFI_EMOJI CLIPHIST WALLPAPER PPD MPV PIPEMIXER STDCXX IMPALA VIRT_MANAGER WLR_RANDR SSHD SYSLOG \
              PORTALS WIREGUARD BLUETOOTH TWO_PHASE BOOT_FALLBACK DROP_INITRAMFS_TOOLS; do
        eval "_bv=\${$_v}"
        case $_bv in
            yes|no) ;;
            yes|YES|Yes|true|TRUE|True|1)
                eval "$_v=yes"; warn "$_v=$_bv means yes; using yes" ;;
            no|NO|No|false|FALSE|False|0)
                eval "$_v=no"; warn "$_v=$_bv means no; using no" ;;
            *) die "$_v must be yes or no (got '$_bv')" ;;
        esac
    done
    # derive XKB layout/variant from the console keymap when not given
    if [ -z "$XKBLAYOUT" ]; then
        _xkb=$(keymap_xkb_defaults)
        XKBLAYOUT=${_xkb%% *}
        [ -z "$XKBVARIANT" ] && XKBVARIANT=${_xkb#* }
    fi
    case $XKBLAYOUT in
        ''|*[!a-zA-Z0-9_,-]*) die "XKBLAYOUT is not a valid layout name: '$XKBLAYOUT'" ;;
    esac
    case $XKBVARIANT in
        *[!a-zA-Z0-9_+,-]*) die "XKBVARIANT is not a valid variant name: '$XKBVARIANT'" ;;
    esac
    if [ "$CLIPHIST" = yes ]; then
        if [ "$DESKTOP" != yes ]; then
            CLIPHIST=no
        elif [ "$ROFI" != yes ]; then
            warn "CLIPHIST=yes needs ROFI=yes; disabling clipboard history"
            CLIPHIST=no
        fi
    fi
    case $ZRAM_FRAC in
        ''|*[!0-9]*) die "ZRAM_FRAC must be a whole number (4 = a quarter of RAM)" ;;
    esac
    [ "$ZRAM_FRAC" -ge 1 ] && [ "$ZRAM_FRAC" -le 64 ] ||
        die "ZRAM_FRAC must be between 1 and 64 (4 = a quarter of RAM)"
    case $KERNEL in linux-stable|linux-lts) ;;
        *) die "KERNEL must be linux-stable or linux-lts" ;; esac
    case $INITRAMFS in booster|initramfs-tools) ;;
        *) die "INITRAMFS must be booster or initramfs-tools" ;; esac
    case $BOOTLOADER in grub|systemd-boot|uki|efistub) ;;
        *) die "BOOTLOADER must be efistub, uki, systemd-boot or grub" ;; esac
    case $NETSTACK in iwd|networkmanager|none) ;;
        *) die "NETSTACK must be iwd, networkmanager or none" ;; esac
    case $NM_WIFI in iwd|"wpa_supplicant") ;;
        *) die "NM_WIFI must be iwd or wpa_supplicant" ;; esac
    case $NOTIFIER in mako|none) ;;
        *) die "NOTIFIER must be mako or none" ;; esac
    case $CHARAWC_DRIVER in gbm|amdgpu|dumb) ;;
        *) die "CHARAWC_DRIVER must be gbm, amdgpu or dumb (got '$CHARAWC_DRIVER')" ;; esac
    case $LOCKER in swaylock|none) ;;
        *) die "LOCKER must be swaylock or none" ;; esac
    case $SCREENSHOT in grim|none) ;;
        *) die "SCREENSHOT must be grim or none" ;; esac
    case $BROWSER in none|librewolf) ;;
        *) die "BROWSER must be none or librewolf" ;; esac
    case $FILEMANAGER in none|thunar|luciole) ;;
        *) die "FILEMANAGER must be none, thunar or luciole" ;; esac
    # Secure Boot signs what the installer knows how to sign: UKIs only.
    # GRUB leaves everything unsigned; systemd-boot signs the loader and
    # boots unsigned kernel/initrd entries.
    if [ "$SECUREBOOT" = yes ]; then
        case $BOOTLOADER in
            uki|efistub) ;;
            *) die "SECUREBOOT=yes needs BOOTLOADER=uki or efistub (with $BOOTLOADER the boot files are not signed)" ;;
        esac
    fi
    # two-phase exists because cbuild refuses to run as root on the target;
    # only the efistub path implements it, and the finish script runs as $USER_NAME
    if [ "$TWO_PHASE" = yes ]; then
        [ "$BOOTLOADER" = efistub ] ||
            die "TWO_PHASE=yes is implemented for BOOTLOADER=efistub only"
        [ "$INITRAMFS" = booster ] ||
            die "TWO_PHASE=yes needs INITRAMFS=booster"
        [ -n "$USER_NAME" ] ||
            die "TWO_PHASE=yes needs USER_NAME: ~/finish-chimera-setup.sh runs as that user"
    fi
    if [ -n "$USER_NAME" ] && [ -z "$USER_PASS" ]; then
        warn "USER_NAME=$USER_NAME with an empty USER_PASS: the account will have no password"
    fi
    if [ "$FDE" = yes ] && [ -z "$FDE_PASS" ]; then
        die "FDE=yes requires FDE_PASS"
    fi
    return 0
}

summary() {
    validate_config
    _fde="no"
    [ "$FDE" = yes ] && _fde="yes (LUKS2)"
    _zram="no"
    [ "$ZRAM" = yes ] && _zram="yes (ram/$ZRAM_FRAC, zstd)"
    _user="${USER_NAME:-<none>}"
    _layer="$BOOTLOADER"
    [ "$BOOTLOADER" = uki ] && _layer="UKI + systemd-boot menu"
    [ "$BOOTLOADER" = efistub ] && _layer="UKI loaded by the firmware (no bootloader)"
    [ "$SECUREBOOT" = yes ] && _layer="$_layer, signed with sbctl"
    if [ "$SECUREBOOT" = yes ] && [ "$TWO_PHASE" = yes ]; then
        info "two-phase + Secure Boot: phase 1 builds and signs the UKI with"
        info "keys that are NOT enrolled yet, so the firmware must stay in setup"
        info "mode until phase 2 enrolls them (it then re-signs every image)"
    fi

    TEXT="target disk      : $DISK
firmware         : $FIRMWARE
boot path        : $_layer
layout           : GPT, ext4 root, no disk swap
zram             : $_zram
full disk crypto : $_fde
kernel           : $KERNEL
initramfs        : $INITRAMFS
hostname         : $HOSTNAME_T
timezone         : $TIMEZONE
keymap / locale  : $KEYMAP ($XKBLAYOUT${XKBVARIANT:+ $XKBVARIANT}) / $LOCALE
terminal         : $TERMINAL_EMU
root password    : $( [ -n "$ROOT_PASS" ] && echo set || echo '<empty!>')
user             : $_user (shell $USER_SHELL)
network          : $NETSTACK
wayland stack    : $DESKTOP
charaWC driver   : $( [ "$DESKTOP" = yes ] && echo "$CHARAWC_DRIVER" || echo "n/a" )
file manager     : $FILEMANAGER
mpv              : $( [ "$DESKTOP" = yes ] && [ "$MPV" = yes ] && echo "mpv (vo=gpu, hwdec=vaapi)" || echo no )
pipemixer        : $( [ "$PIPEMIXER" = yes ] && echo installed || echo no )
bluetooth        : $( [ "$BLUETOOTH" = yes ] && echo "bluez + bluetui" || echo no )
stdc++ runtime   : $( [ "$STDCXX" = yes ] && echo "gcc-stdc++-libs + libgcc-chimera" || echo no )
impala           : $( [ "$IMPALA" = yes ] && echo installed || echo no )
virt-manager     : $( [ "$VIRT_MANAGER" = yes ] && echo "virt-manager + QEMU/KVM" || echo no )
clipboard        : $( [ "$DESKTOP" = yes ] && [ "$CLIPHIST" = yes ] && echo cliphist || echo none )
syslog           : $( [ "$SYSLOG" = yes ] && echo "syslog-ng enabled" || echo "disabled" )

THIS WILL DESTROY ALL DATA ON $DISK."

    if have_dialog && [ "$YES" != 1 ]; then
        dialog --backtitle "chimera-install $VERSION" --title "Confirm installation" \
            --yes-label "Install" --no-label "Abort" \
            --yesno "$TEXT" 24 78 3>/dev/tty >/dev/tty 2>&1 </dev/tty ||
            die "aborted by user"
    else
        printf '\n%s\n\n' "$TEXT"
        [ "$YES" = 1 ] || yesno "Proceed?" no || die "aborted by user"
    fi
    log "summary confirmed"
}

# ---------------------------------------------------------------------------
# disk handling
# ---------------------------------------------------------------------------
