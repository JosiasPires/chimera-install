#!/bin/sh
#
# chimera-install -- interactive Chimera Linux installer
#
# A single-file installer for a lean Chimera Linux system aimed at a
# pure-Wayland desktop (charawc / neuswc / neuwld), with:
#
#   * GPT partitioning (UEFI or BIOS), ext4 root, optional swap, optional zram
#   * optional full disk encryption (LUKS2, argon2id) with the console keymap
#     loaded before the passphrase prompt
#   * Booster initramfs built from source (initramfs-tools as fallback)
#   * three boot paths: GRUB, systemd-boot, or EFI stub + UKI
#     (with optional Secure Boot signing through sbctl)
#   * mksh as login shell, iwd + dhcpcd (or NetworkManager) for the network
#   * foot as the terminal
#   * the charaWC stack as prebuilt packages (built in CI), or cports
#     packages through the cports templates shipped with this repository
#
# Runs from a Chimera live ISO (base image) as root:
#
#   curl -fsSLO https://example.invalid/chimera-install.sh
#   sh chimera-install.sh
#
# Written against the rolling Chimera repository (apk v3, dinit, musl).
# License: BSD-2-Clause

set -u

PROGNAME=${0##*/}
VERSION="0.2.0"

# ---------------------------------------------------------------------------
# defaults (all overridable from an answer file)
# ---------------------------------------------------------------------------
TARGET=/mnt/target
LOG=/tmp/chimera-install.log

DISK=""
FIRMWARE="auto"          # auto|uefi|bios
SWAP_SIZE="0"            # always 0: the only swap is zram (no disk partition)
ZRAM="yes"               # yes = compressed RAM swap via dinit-zram (the only swap)
ZRAM_FRAC="4"            # size = ram / ZRAM_FRAC
FDE="no"
FDE_PASS=""
ESP_SIZE=""              # default: 512M for grub, 1G for systemd-boot/UKI
KERNEL="linux-stable"    # linux-stable|linux-lts
INITRAMFS="booster"      # booster|initramfs-tools
BOOTLOADER="efistub"     # efistub|uki|systemd-boot|grub (efistub = no bootloader)
SECUREBOOT="no"          # no|yes (sign with sbctl; uki/systemd-boot only)
SBCTL_MS="yes"           # yes = also enroll Microsoft certs when enrolling keys
HOSTNAME_T="chimera"
TIMEZONE="UTC"
KEYMAP="us"
# Wayland/XKB layout exported to charaWC and other Wayland clients as
# XKB_DEFAULT_LAYOUT / XKB_DEFAULT_VARIANT (libxkbcommon).  Empty means derive
# it from the console KEYMAP; answer keys XKBLAYOUT/XKBVARIANT override it.
XKBLAYOUT=""
XKBVARIANT=""
LOCALE="C.UTF-8"
ROOT_PASS=""
USER_NAME=""
USER_PASS=""
USER_GROUPS="wheel,video,input,render,audio,network"
USER_SHELL="/bin/bash"
NETSTACK="iwd"           # iwd|networkmanager|none
GRUB_SERIAL="no"          # yes = console=ttyS0,115200 + a getty on the serial port
                          # (headless boxes and VMs driven by `virsh console`); answer-file only
DESKTOP="yes"
# charaWC DRM backend chosen for the installed session: gbm|amdgpu|dumb
CHARAWC_DRIVER="gbm"
EXTRA_PKGS=""
TERMINAL_EMU="foot"
# charawc draws the wallpaper with libspng, and libspng reads PNG. Wikimedia
# serves this painting as a JPEG, so a PNG rendered from it is published beside
# the packages: the install then downloads a file the compositor can actually
# load, instead of one it silently refuses.
WALLPAPER_URL="https://josiaspires.github.io/chimera-install/wallpapers/bacher-erloest.png"
# second wallpaper source: upload.wikimedia.org refuses some networks, and the
# two-phase test once came out with a black desktop because of it. It has to be
# a PNG too: charawc decodes with libspng, and the old URL here was a .jpg saved
# under a .png name -- a wallpaper that never loaded. This one is our own site.
WALLPAPER_URL_2="https://josiaspires.github.io/chimera-install/wallpapers/brejo.png"
# pinned: the font is a release asset, not an apk
SPACEMONO_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/SpaceMono.zip"
WALLPAPER_FILE="/usr/share/backgrounds/bacher-erloest.png"

YES=0
ANSWERS=""
# spare device to keep apk's downloaded packages between installs (see
# APK_CACHE_DEV in the answer file); empty = no cache, apk uses the target fs
APK_CACHE_DEV=""
# forced screen mode, written as video=<SCREEN_MODE> (CONNECTOR:WxH[@Hz])
SCREEN_MODE=""
# extra kernel parameters appended to the cmdline (answer-file only)
KERNEL_EXTRA=""
DKEEP=0                  # keep go/git after building booster
DROP_INITRAMFS_TOOLS="no" # yes = apk del initramfs-tools (booster replaces it)
BOOT_FALLBACK="yes"       # yes = keep an initramfs-tools entry as a rescue path
TWO_PHASE="no"            # yes = base now, booster+UKI by ~/finish-chimera-setup.sh
FASTFETCH="yes"           # yes = install fastfetch with the Glenda ASCII art
BLE="yes"                 # yes = install ble.sh (bash line editor)
STARSHIP="yes"            # yes = install starship prompt
FILEMANAGER="none"        # none|thunar|luciole
WALLPAPER="yes"           # no = do not download a wallpaper at all
AUTOLOGIN="yes"           # yes (with FDE) = log in on tty1 automatically
ROFI="yes"                # app menu (packaged)
NOTIFIER="mako"           # mako|none (Chimera main; Wayland-native, layer-shell)
SPACEMONO="yes"           # SpaceMono Nerd Font (release asset, not packaged)
ROFI_EMOJI="yes"          # rofi emoji picker (rofi script mode + wl-copy)
CLIPHIST="yes"            # cliphist + rofi picker on super+v (needs ROFI=yes)
BROWSER="none"            # none|librewolf (super+f)
PPD="yes"                 # power-profiles-daemon (power-saver/balanced/performance)
MPV="yes"                 # yes (desktop) = mpv + ~/.config/mpv/mpv.conf (vo=gpu, hwdec=vaapi)
PIPEMIXER="yes"           # yes = pipemixer TUI PipeWire volume control
BLUETOOTH="no"            # yes = bluez + bluetui (bluez pulls its dinit service and pipewire bluetooth)
STDCXX="yes"              # yes = libstdc++/libgcc runtime (Node/Electron/prebuilt apps); default/recommended
IMPALA="no"               # yes = impala TUI Wi-Fi manager (talks to iwd)
VIRT_MANAGER="no"         # yes = virt-manager + QEMU/KVM virtual machines
# charawc speaks wlr-output-management, so wlr-randr finally does something
WLR_RANDR="yes"           # wlr-randr (output mode/scale/rotation control)
SSHD="yes"                   # yes = enable sshd
SYSLOG="yes"                 # yes = enable syslog-ng (/var/log/messages); default/recommended
NM_WIFI="iwd"                # iwd|wpa_supplicant (backend do NetworkManager)
EDITOR_BIN="nano"            # default editor (nano|vi|hx)
# session-lock client for super+l. hyprlock is what was asked for, but
# Chimera does not package it; swaylock speaks ext-session-lock-v1, which
# neuswc (libswc) implements -- the compositor only has to be running.
LOCKER="swaylock"            # swaylock|none
SCREENSHOT="grim"            # grim|none (grim + slurp for area grabs)
PORTALS="yes"                # yes = xdg-desktop-portal + the gtk backend
WIREGUARD="no"               # yes = wireguard-tools + wg-quick + nftables + openresolv (VPN client)
EXTRAS_URL="https://raw.githubusercontent.com/JosiasPires/chimera-install/main/extras"
# prebuilt charaWC stack (built in CI, nothing compiled on the target). Defaults
# the chimera-suckless overlay; override to use your own repository.
PREBUILT_REPO="https://josiaspires.github.io/chimera-install/apk/extra/x86_64"
# Overridable from an answer file (PREBUILT_REPO=...) or by editing this line.
# If the repository publishes a valid APKINDEX.tar.gz, apk can add the packages
# by name and track them; otherwise the installer falls back to listing the
# directory through the GitHub API and installing the .apk files by URL.
PREBUILT_KEY=""              # optional explicit key URL; otherwise <repo>/keys/NAME decides
# sha256 of the repository public key file, pinned here on purpose: the key is
# fetched and hashed BEFORE the disk is wiped, and a mismatch aborts the
# install. There is no --allow-untrusted fallback. Override it in an answer file
# together with PREBUILT_REPO/PREBUILT_KEY when pointing at another repository.
PREBUILT_KEY_SHA256="a5f89e964e2a7bb7b9be5de57a1af3950c02b197710182b0b8af3df43d79ba7f"

# runtime facts filled in by preflight
UEFI_BOOT=0
BIOSBOOT_PART=""
BOOT_PART=""
ESP_PART=""
SWAP_PART=""
ROOT_PART=""
ROOT_DEV=""
ESP_IS_BOOT=0
CRYPT_NAME="cryptroot"
KVER=""
UCODE_IMG=""
HAVE_EFIVARS=0

# ---------------------------------------------------------------------------
# logging / ui primitives
# ---------------------------------------------------------------------------
log() {
    printf '%s\n' "$*" >>"$LOG"
}

msg() {
    log "$*"
    printf '\033[1;36m==>\033[0m %s\n' "$*"
}

info() {
    log "  $*"
    printf '    %s\n' "$*"
}

warn() {
    log "WARN: $*"
    printf '\033[1;33m[!]\033[0m %s\n' "$*"
}

die() {
    log "FATAL: $*"
    printf '\033[1;31m[error]\033[0m %s\n' "$*" >&2
    printf '\033[1;31m[error]\033[0m full log: %s\n' "$LOG" >&2
    # $LOG lives in the live system's tmpfs, so a failed install loses its own
    # evidence on the next reboot. The target is normally still mounted here:
    # leave the log inside it, where it can be read from the host afterwards.
    if [ -n "${TARGET:-}" ] && mountpoint -q "$TARGET" 2>/dev/null; then
        mkdir -p "$TARGET/var/log" 2>/dev/null
        cp "$LOG" "$TARGET/var/log/chimera-install.log" 2>/dev/null || true
    fi
    exit 1
}

have() {
    command -v "$1" >/dev/null 2>&1
}

# Chimera ships a BSD-style sed: -i takes a mandatory extension argument, so
# "sed -i 's/x/y/' file" fails there ("undefined label", "may not be used with
# stdin"). Edit through a temp file instead of relying on -i.
sed_inplace() {
    _sf=$1
    shift
    sed "$@" "$_sf" >"$_sf.chimera-install" && mv "$_sf.chimera-install" "$_sf"
}

# input always comes from the controlling terminal, so the script also works
# when it is piped: curl -fsSL URL | sh
in_tty() {
    if [ -r /dev/tty ]; then
        printf '%s' "$1" >/dev/tty
        IFS= read -r REPLY </dev/tty || REPLY=""
    else
        printf '%s' "$1"
        IFS= read -r REPLY || REPLY=""
    fi
}

# same, with echo off -- for passphrases and passwords
in_tty_secret() {
    if [ -r /dev/tty ]; then
        printf '%s' "$1" >/dev/tty
        _tty_state=$(stty -g </dev/tty 2>/dev/null)
        [ -n "$_tty_state" ] && stty -echo </dev/tty 2>/dev/null
        IFS= read -r REPLY </dev/tty || REPLY=""
        [ -n "$_tty_state" ] && stty "$_tty_state" </dev/tty 2>/dev/null
        printf '\n' >/dev/tty
    else
        printf '%s' "$1"
        IFS= read -r REPLY || REPLY=""
    fi
}

have_dialog() {
    # `tty` prints "not a tty" on stdout when there is no terminal, so the old
    # string test was always true and the plain-prompt fallback was dead code
    { [ -t 0 ] || [ -t 2 ]; } && have dialog
}

# ask <varname> <question> [default] [optional]
# optional=yes accepts an empty answer; without it an empty answer is an error,
# which is what a required field means
ask() {
    _var=$1
    _q=$2
    _d=${3-}
    _opt=${4-no}
    if have_dialog; then
        # every prompt goes through dialog: a wizard that switches between the
        # blue TUI and a plain console line reads as two different programs
        REPLY=$(dialog --backtitle "chimera-install $VERSION" --title "chimera-install" \
            --inputbox "$_q" 10 72 "$_d" 3>&1 1>&2 2>&3 3>/dev/tty) ||
            die "aborted by user"
        [ -n "$REPLY" ] || REPLY=$_d
        [ -n "$REPLY" ] || [ "$_opt" = yes ] || die "$_q is required"
    elif [ -n "$_d" ]; then
        in_tty "$_q [$_d]: "
        [ -n "$REPLY" ] || REPLY=$_d
    else
        in_tty "$_q: "
        if [ "$_opt" != yes ]; then
            while [ -z "$REPLY" ]; do in_tty "$_q (required): "; done
        fi
    fi
    log "answer $_q = $REPLY"
    eval "$_var=\$REPLY"
}

# ask_secret <varname> <question>  (asked twice, never logged)
ask_secret() {
    _var=$1
    _q=$2
    if have_dialog; then
        while :; do
            _s1=$(dialog --backtitle "chimera-install $VERSION" --title "chimera-install" \
                --insecure --passwordbox "$_q" 10 72 3>&1 1>&2 2>&3 3>/dev/tty) ||
                die "aborted by user"
            [ -n "$_s1" ] || { warn "empty value not allowed"; continue; }
            _s2=$(dialog --backtitle "chimera-install $VERSION" --title "chimera-install" \
                --insecure --passwordbox "$_q (again)" 10 72 3>&1 1>&2 2>&3 3>/dev/tty) ||
                die "aborted by user"
            [ "$_s1" = "$_s2" ] && break
            warn "values do not match, try again"
        done
        eval "$_var=\$_s1"
        log "answer $_q = <hidden>"
        return 0
    fi
    while :; do
        in_tty_secret "$_q: "
        _s1=$REPLY
        [ -n "$_s1" ] || { warn "empty value not allowed"; continue; }
        in_tty_secret "$_q (again): "
        [ "$_s1" = "$REPLY" ] && break
        warn "values do not match, try again"
    done
    eval "$_var=\$_s1"
    log "answer $_q = <hidden>"
}

yesno() {
    _q=$1
    _d=${2-no}
    if have_dialog; then
        if [ "$_d" = yes ]; then
            dialog --backtitle "chimera-install $VERSION" --title "chimera-install" \
                --yes-label "Yes" --no-label "No" --yesno "$_q" 10 72 \
                3>&1 1>&2 2>&3 3>/dev/tty
        else
            dialog --backtitle "chimera-install $VERSION" --title "chimera-install" \
                --defaultno --yes-label "Yes" --no-label "No" --yesno "$_q" 10 72 \
                3>&1 1>&2 2>&3 3>/dev/tty
        fi
        case $? in
            0) REPLY=yes ;;
            1) REPLY=no ;;
            *) die "aborted by user" ;;
        esac
    else
        in_tty "$_q [$_d]: "
        [ -n "$REPLY" ] || REPLY=$_d
    fi
    log "answer $_q = $REPLY"
    case $REPLY in
        y|Y|yes|YES|s|S|sim) return 0 ;;
        *) return 1 ;;
    esac
}

# menu <title> <question> <default-item> <item1> <item2> ...
# items are "tag|label"; the chosen tag ends up in $MENU_RESULT
menu() {
    _mt=$1
    _mq=$2
    _md=$3
    shift 3
    # one "tag|label" per line: the labels contain spaces and commas, and the
    # old "tag label tag label" string went through word splitting, so dialog
    # got nine arguments for two items ("Expected 2 arguments, found extra N")
    _list=$(printf '%s\n' "$@")
    if have_dialog; then
        set --
        while IFS='|' read -r _tag _label; do
            set -- "$@" "$_tag" "$_label"
        done <<EOF
$_list
EOF
        MENU_RESULT=$(dialog --backtitle "chimera-install $VERSION" --title "$_mt" \
            --default-item "$_md" --menu "$_mq" 22 78 12 "$@" \
            3>&1 1>&2 2>&3 3>/dev/tty) || die "aborted by user"
    else
        printf '\n--- %s ---\n%s\n' "$_mt" "$_mq" >&2
        while IFS='|' read -r _tag _label; do
            printf '  %-24s %s\n' "$_tag" "$_label" >&2
        done <<EOF
$_list
EOF
        ask _MENU_IN "$_mq" "$_md"
        MENU_RESULT=$_MENU_IN
    fi
    log "menu $_mt -> $MENU_RESULT"
}

# ---------------------------------------------------------------------------
# arguments / answer file
# ---------------------------------------------------------------------------
usage() {
    cat <<EOF
$PROGNAME $VERSION -- interactive Chimera Linux installer

usage: $PROGNAME [options]

  -a FILE   read answers from FILE (KEY=VALUE lines) instead of asking
  -y        never ask for the final confirmation (for -a runs)
  -l FILE   log file (default $LOG)
  -t DIR    target mount point (default $TARGET)
  -c        environment check only, then exit
  -h        this help

Answer file keys:
  DISK FIRMWARE ZRAM ZRAM_FRAC FDE FDE_PASS ESP_SIZE KERNEL
  INITRAMFS BOOTLOADER SECUREBOOT SBCTL_MS HOSTNAME_T TIMEZONE KEYMAP LOCALE NETSTACK
  GRUB_SERIAL DESKTOP EXTRA_PKGS USER_NAME
  USER_GROUPS USER_SHELL ROOT_PASS USER_PASS DKEEP CHARAWC_DRIVER

Interactive answers are read from the terminal, so the installer can be piped:
  curl -fsSL URL | sh
EOF
}

load_answers() {
    [ -f "$ANSWERS" ] || die "answer file not found: $ANSWERS"
    # answer files edited on Windows arrive with CRLF, and a trailing CR in
    # FDE_PASS is a password nobody types correctly
    # `|| [ -n "$line" ]`: a file with no newline after the last line (common
    # after an edit) used to lose its last KEY=VALUE silently
    while IFS= read -r line || [ -n "$line" ]; do
        # ${line%\r} is NOT "strip a CR": in POSIX sh the backslash escapes the
        # r, so it strips a trailing "r" -- that is how INITRAMFS=booster turned
        # into "booste" and the install quietly used initramfs-tools
        line=$(printf '%s' "$line" | tr -d '\r')
        case $line in
            ''|'#'*) continue ;;
        esac
        key=${line%%=*}
        val=${line#*=}
        case $key in
            DISK|FIRMWARE|ZRAM|ZRAM_FRAC|FDE|FDE_PASS|ESP_SIZE| \
            KERNEL|INITRAMFS|BOOTLOADER|SECUREBOOT|HOSTNAME_T| \
            TIMEZONE|KEYMAP|LOCALE|NETSTACK|GRUB_SERIAL|DESKTOP| \
            EXTRA_PKGS|USER_NAME|USER_GROUPS|SBCTL_MS| \
            WALLPAPER_URL|USER_SHELL|ROOT_PASS|USER_PASS|DKEEP|DROP_INITRAMFS_TOOLS|BOOT_FALLBACK| \
            TWO_PHASE|FASTFETCH|BLE|STARSHIP|FILEMANAGER|WALLPAPER| \
            AUTOLOGIN|ROFI|NOTIFIER| \
            SPACEMONO|EXTRAS_URL|PPD|MPV|PIPEMIXER|STDCXX|IMPALA|VIRT_MANAGER|WLR_RANDR|PORTALS|WIREGUARD|ROFI_EMOJI|CLIPHIST|BROWSER|LOCKER|SCREENSHOT|BLUETOOTH| \
            XKBLAYOUT|XKBVARIANT| \
            PREBUILT_REPO|PREBUILT_KEY|PREBUILT_KEY_SHA256|SSHD|SYSLOG|NM_WIFI|EDITOR|EDITOR_BIN| \
            APK_CACHE_DEV|APK_CACHE_FORMAT|KERNEL_EXTRA|SCREEN_MODE|CHARAWC_DRIVER)
                eval "$key=\$val"
                # EDITOR is the name everyone reaches for; the installer reads
                # EDITOR_BIN, so an answer file with EDITOR=nano used to be
                # accepted and silently ignored
                [ "$key" = EDITOR ] && EDITOR_BIN=$val
                ;;
            WALLUST|MOJITO|CHUM|SWIV|WAWA|SCREENLOCK|HST|NEAR|WAYLAND_IMPL|KMSCON|SWAP_SIZE|DESKTOP_SOURCE|CPORTS|CPORTS_TEMPLATES|DRM_DRIVER)
                # keys that no longer exist: the bar is charabar, the compositor
                # draws the wallpaper, the lock is swaylock, the terminal comes
                # from Chimera, and nothing is compiled from source during the
                # install. Warn instead of dying so an answers file written for
                # an older version still installs.
                warn "answer file: $key is no longer used (ignored)"
                ;;
            *) die "unknown key in answer file: $key" ;;
        esac
    done <"$ANSWERS"
    log "loaded answers from $ANSWERS"
}

# ---------------------------------------------------------------------------
# preflight
# ---------------------------------------------------------------------------
preflight() {
    msg "Preflight checks"

    [ "$(id -u)" = 0 ] || die "this installer must run as root"
    [ -x /usr/bin/chimera-bootstrap ] ||
        die "chimera-bootstrap not found -- boot the Chimera live ISO (base image)"
    # every command the installer itself calls, with the Chimera package that
    # provides it (verified through https://pkgs.chimera-linux.org cmd: search)
    _need="apk blkid sfdisk mkfs.ext4 mkfs.vfat mkswap wipefs uuidgen mount
umount chroot cryptsetup openssl fsck.fat"
    for c in $_need; do
        have "$c" || die "required command missing: $c (apk add dosfstools util-linux-mkfs util-linux-uuid-progs openssl3 cryptsetup)"
    done
    if ! have curl && ! have fetch; then
        die "neither curl nor fetch is available; cannot download the repository key"
    fi

    if [ -d /run/live ]; then
        info "live media detected"
    else
        warn "no live media detected -- make sure this is not a system you care about"
    fi

    HAVE_EFIVARS=0
    [ -d /sys/firmware/efi/efivars ] && HAVE_EFIVARS=1
    if [ -d /sys/firmware/efi ]; then
        UEFI_BOOT=1
        info "booted in UEFI mode"
    else
        info "booted in BIOS mode"
        warn "no EFI variables: firmware boot entries cannot be created from here,"
        warn "the bootloader will be installed to the removable fallback path instead"
    fi

    # a plain TCP connect: ICMP is often filtered and would look like "no network"
    if (have curl && curl -fsS -m 8 -o /dev/null https://repo.chimera-linux.org/) ||
        (have ping && ping -c1 -W3 -q repo.chimera-linux.org >/dev/null 2>&1); then
        info "network is up and the Chimera repository is reachable"
    else
        warn "no connectivity to repo.chimera-linux.org"
        warn "bring the network up first (nmtui, or: apk add iwd && iwctl)"
        yesno "Continue anyway?" no || exit 1
    fi

    # the 'user' repository carries iwd, mksh and friends
    if ! grep -qs '/user' /usr/lib/apk/repositories.d/*.list /etc/apk/repositories.d/*.list; then
        info "adding the 'user' package repository to the live environment"
        mkdir -p /etc/apk/repositories.d
        cat >/etc/apk/repositories.d/02-repo-user.list <<'EOS'
set -default CHIMERA_REPO_URL=https://repo.chimera-linux.org
set -default CHIMERA_REPO_RELEASE=current

v3 ${CHIMERA_REPO_URL}/${CHIMERA_REPO_RELEASE}/user
EOS
        apk update >>"$LOG" 2>&1 || warn "apk update failed"
    fi

    if ! have dialog; then
        info "installing dialog into the live environment"
        apk add --no-cache dialog >>"$LOG" 2>&1 ||
            warn "could not install dialog, falling back to plain prompts"
    fi

    mkdir -p "$TARGET"
}

# ---------------------------------------------------------------------------
# wizard
# ---------------------------------------------------------------------------
list_disks() {
    for sysd in /sys/block/*; do
        name=${sysd##*/}
        dev=/dev/$name
        case $name in
            loop*|sr*|ram*|zram*|dm-*|md*|nbd*) continue ;;
        esac
        [ -b "$dev" ] || continue
        size=$(cat "$sysd/size" 2>/dev/null || echo 0)
        [ "$size" -gt 8388608 ] || continue
        # anything currently mounted is the live medium, not a candidate
        lsblk -nlo MOUNTPOINT "$dev" 2>/dev/null | grep -q . && continue
        model=$(cat "$sysd/device/model" 2>/dev/null | tr -s ' ' | sed 's/ *$//')
        if [ -z "$model" ]; then
            case $name in
                vd*)     model="virtio disk" ;;
                nvme*)   model="NVMe" ;;
                sd*)     model="SCSI/SATA disk" ;;
                mmcblk*) model="eMMC/SD card" ;;
                *)       model="disk" ;;
            esac
        fi
        gib=$(awk -v s="$size" 'BEGIN{printf "%.0f", s*512/1073741824}')
        printf '%s|%s GiB, %s\n' "$dev" "$gib" "$model"
    done
}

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
close_mappings() {
    for _m in /dev/mapper/*; do
        [ -b "$_m" ] || continue
        _name=${_m##*/}
        # -s walks up the stacking chain, towards the backing partition
        for _s in $(lsblk -snl -o NAME "$_m" 2>/dev/null | tail -n +2); do
            case "/dev/$_s" in
                "${DISK}"?*) cryptsetup close "$_name" 2>/dev/null ||
                    dmsetup remove "$_name" 2>/dev/null ;;
            esac
        done
    done
}

wipe_disk() {
    msg "Wiping signatures on $DISK"

    [ -d "$TARGET" ] && umount_pseudo
    if mountpoint -q "$TARGET"; then
        umount -R "$TARGET" 2>/dev/null || umount -R -l "$TARGET" 2>/dev/null ||
            die "could not unmount $TARGET"
    fi
    for _p in "${DISK}"?*; do
        [ -b "$_p" ] || continue
        grep -q "^$_p " /proc/mounts && umount -f "$_p" 2>/dev/null
        swapoff "$_p" 2>/dev/null
    done
    close_mappings
    # a volume group that came up at boot keeps the disk busy
    if have vgchange; then
        vgchange -an >>"$LOG" 2>&1 || true
    fi
    udevadm settle 2>/dev/null || sleep 1

    dd if=/dev/zero of="$DISK" bs=1M count=8 conv=fsync >>"$LOG" 2>&1
    wipefs -a "$DISK" >>"$LOG" 2>&1 || true
    sync
}

partition_disk() {
    msg "Creating GPT layout on $DISK"

    # systemd-boot and UKIs need the ESP at /boot; GRUB can use /boot/efi
    [ "$BOOTLOADER" = grub ] || ESP_IS_BOOT=1
    if [ -z "$ESP_SIZE" ]; then
        if [ "$ESP_IS_BOOT" = 1 ]; then ESP_SIZE=1G; else ESP_SIZE=512M; fi
    fi

    _swap=$SWAP_SIZE
    [ "$_swap" = 0 ] && _swap=""

    _layout=$(mktemp)
    printf 'label: gpt\nlabel-id: %s\n\n' "$(uuidgen)" >"$_layout"

    ROLES=""
    add_part() { # role size type-guid name
        if [ -n "$2" ]; then
            printf 'size=%s, type=%s, name="%s"\n' "$2" "$3" "$4" >>"$_layout"
        else
            printf 'type=%s, name="%s"\n' "$3" "$4" >>"$_layout"
        fi
        ROLES="$ROLES $1"
    }

    # Firmware only falls back to removable-media boot on a disk whose ESP is
    # easy to find -- observed with OVMF: with a 1 MiB BIOS-boot partition in
    # front of the ESP the firmware never tried the disk at all. So for the
    # non-GRUB layouts the ESP goes first and the BIOS-boot partition is only
    # created when GRUB on BIOS might need it.
    if [ "$BOOTLOADER" = grub ]; then
        add_part biosboot 1M 21686148-6449-6E6F-744E-656564454649 biosboot
        [ "$FIRMWARE" = uefi ] &&
            add_part esp "$ESP_SIZE" C12A7328-F81F-11D2-BA4B-00A0C93EC93B esp
    else
        add_part esp "$ESP_SIZE" C12A7328-F81F-11D2-BA4B-00A0C93EC93B esp
    fi
    # GRUB + LUKS: /boot has to be readable by the bootloader, so it lives on
    # its own unencrypted ext4 partition; booster then unlocks the root
    [ "$FDE" = yes ] && [ "$ESP_IS_BOOT" = 0 ] &&
        add_part boot 1G 0FC63DAF-8483-4772-8E79-3D69D8477DE4 boot
    [ -n "$_swap" ] &&
        add_part swap "$_swap" 0657FD6D-A4AB-43C4-84E5-0933C84B4F4F swap
    add_part root "" 0FC63DAF-8483-4772-8E79-3D69D8477DE4 root

    mv "$_layout" "$TARGET.layout"
    log "partition table:"
    cat "$TARGET.layout" >>"$LOG"

    if ! sfdisk --wipe-partitions always "$DISK" <"$TARGET.layout" >>"$LOG" 2>&1; then
        warn "sfdisk reported the disk as busy, retrying with --force"
        sfdisk --force --wipe-partitions always "$DISK" <"$TARGET.layout" >>"$LOG" 2>&1 ||
            die "sfdisk failed (see $LOG)"
    fi
    partprobe "$DISK" 2>/dev/null || true
    udevadm settle 2>/dev/null || sleep 1

    _sfx=""
    case $DISK in
        *[0-9]) _sfx=p ;;
    esac
    BIOSBOOT_PART=""
    ESP_PART=""
    BOOT_PART=""
    SWAP_PART=""
    ROOT_PART=""
    _n=0
    for _r in $ROLES; do
        _n=$((_n + 1))
        _dev="${DISK}${_sfx}${_n}"
        case $_r in
            biosboot) BIOSBOOT_PART=$_dev ;;
            esp) ESP_PART=$_dev ;;
            boot) BOOT_PART=$_dev ;;
            swap) SWAP_PART=$_dev ;;
            root) ROOT_PART=$_dev ;;
        esac
    done

    for _p in "$BIOSBOOT_PART" "$ESP_PART" "$BOOT_PART" "$SWAP_PART" "$ROOT_PART"; do
        [ -n "$_p" ] || continue
        [ -b "$_p" ] || die "expected partition $_p does not exist"
    done
    if [ "$ESP_IS_BOOT" = 1 ]; then
        info "esp=${ESP_PART:-none} (mounted at /boot, first partition) swap=${SWAP_PART:-none} root=$ROOT_PART"
    else
        info "esp=${ESP_PART:-none} (mounted at /boot/efi) boot=${BOOT_PART:-<inside root>} swap=${SWAP_PART:-none} root=$ROOT_PART"
    fi
}

format_target() {
    msg "Formatting"
    close_mappings
    udevadm settle 2>/dev/null || sleep 2

    if [ "$FDE" = yes ]; then
        msg "Creating LUKS2 container on $ROOT_PART"
        _keyfile=$(mktemp /run/luks.XXXXXX)
        chmod 600 "$_keyfile"
        printf '%s' "$FDE_PASS" >"$_keyfile"
        cryptsetup -q luksFormat --type luks2 --cipher aes-xts-plain64 \
            --key-size 512 --hash sha512 --pbkdf argon2id \
            --label "$CRYPT_NAME" --key-file "$_keyfile" "$ROOT_PART" >>"$LOG" 2>&1 ||
            die "cryptsetup luksFormat failed"
        cryptsetup -q open --key-file "$_keyfile" "$ROOT_PART" "$CRYPT_NAME" >>"$LOG" 2>&1 ||
            die "cryptsetup open failed"
        rm -f "$_keyfile"
        ROOT_DEV="/dev/mapper/$CRYPT_NAME"
    else
        ROOT_DEV=$ROOT_PART
    fi

    msg "Creating ext4 on $ROOT_DEV"
    mkfs.ext4 -q -F -L root -m 1 "$ROOT_DEV" >>"$LOG" 2>&1 || die "mkfs.ext4 failed"

    if [ -n "$BOOT_PART" ]; then
        msg "Creating ext4 on $BOOT_PART (/boot)"
        mkfs.ext4 -q -F -L boot -m 0 "$BOOT_PART" >>"$LOG" 2>&1 ||
            die "mkfs.ext4 (/boot) failed"
    fi
    if [ -n "$ESP_PART" ]; then
        mkfs.vfat -F32 -n ESP "$ESP_PART" >>"$LOG" 2>&1 || die "mkfs.vfat failed"
    fi
    if [ -n "$SWAP_PART" ]; then
        mkswap -L swap "$SWAP_PART" >>"$LOG" 2>&1 || die "mkswap failed"
        swapon "$SWAP_PART" || warn "could not activate swap"
    fi
}

mount_target() {
    msg "Mounting target"
    umount -R "$TARGET" 2>/dev/null
    mkdir -p "$TARGET" || die "could not create $TARGET"
    mount "$ROOT_DEV" "$TARGET" || die "mount $ROOT_DEV failed"
    chmod 755 "$TARGET"
    mkdir -p "$TARGET/boot"
    if [ -n "$BOOT_PART" ]; then
        mount "$BOOT_PART" "$TARGET/boot" || die "could not mount /boot"
    fi
    if [ -n "$ESP_PART" ]; then
        if [ "$ESP_IS_BOOT" = 1 ]; then
            mount "$ESP_PART" "$TARGET/boot" || die "could not mount the ESP on /boot"
        else
            mkdir -p "$TARGET/boot/efi"
            mount "$ESP_PART" "$TARGET/boot/efi" || die "could not mount the ESP"
        fi
    fi

    # apk keeps every .apk it downloads under /var/cache/apk, which is worth
    # ~1.3 GB for a desktop install -- thrown away with the target filesystem on
    # every run. Pointing APK_CACHE_DEV at a spare device keeps them, so a
    # repeated install only re-downloads what changed. Test harnesses use this.
    if [ -n "$APK_CACHE_DEV" ] && [ -b "$APK_CACHE_DEV" ]; then
        mkdir -p "$TARGET/var/cache/apk"
        # this is the only mkfs that does not follow the confirmed summary, so it
        # never runs on its own: pointing APK_CACHE_DEV at the wrong device would
        # erase it without a word. Format it yourself (mkfs.ext4) or set
        # APK_CACHE_FORMAT=yes, which is what the test harness does.
        if [ -z "$(blkid -o value -s TYPE "$APK_CACHE_DEV" 2>/dev/null)" ]; then
            if [ "${APK_CACHE_FORMAT:-no}" = yes ]; then
                mkfs.ext4 -q -F "$APK_CACHE_DEV" >>"$LOG" 2>&1 ||
                    warn "could not format the apk cache device $APK_CACHE_DEV"
            else
                warn "$APK_CACHE_DEV has no filesystem; not formatting it (set APK_CACHE_FORMAT=yes to allow that)"
            fi
        fi
        if mount "$APK_CACHE_DEV" "$TARGET/var/cache/apk"; then
            info "apk cache: $APK_CACHE_DEV (packages are reused between installs)"
        else
            warn "could not mount the apk cache device $APK_CACHE_DEV"
        fi
    fi
}

# ---------------------------------------------------------------------------
# base system
# ---------------------------------------------------------------------------
bootstrap_system() {
    msg "Installing the Chimera base system (network installation)"
    # base-full is the only base: base-bootstrap pulls a curated list that was
    # aimed at a small on-disk footprint, and disk size turned out not to be a
    # goal of this project at all
    _base="base-full"
    info "base package: $_base"
    chimera-bootstrap -f "$TARGET" "$_base" >>"$LOG" 2>&1 ||
        die "chimera-bootstrap failed (see $LOG)"

    mkdir -p "$TARGET/etc/apk/repositories.d"
    cat >"$TARGET/etc/apk/repositories.d/02-repo-user.list" <<'EOS'
set -default CHIMERA_REPO_URL=https://repo.chimera-linux.org
set -default CHIMERA_REPO_RELEASE=current

v3 ${CHIMERA_REPO_URL}/${CHIMERA_REPO_RELEASE}/user
EOS

    cp /etc/resolv.conf "$TARGET/etc/resolv.conf" 2>/dev/null || true
}

mount_pseudo() {
    # /run is a tmpfs here, not a rbind of the live /run: binding it copies
    # /run/live into the installed system (the official chimera-chroot uses a
    # private directory too). /dev, /proc and /sys are shared on purpose.
    [ -d "$TARGET/run" ] || mkdir -p "$TARGET/run"
    mountpoint -q "$TARGET/run" || mount -t tmpfs -o mode=755,size=16M tmpfs "$TARGET/run" ||
        die "could not mount a tmpfs on $TARGET/run"
    for d in dev proc sys; do
        [ -d "$TARGET/$d" ] || mkdir -p "$TARGET/$d"
        mountpoint -q "$TARGET/$d" && continue
        mount --rbind "/$d" "$TARGET/$d" || die "could not bind /$d"
        # without rslave the mounts inherit the parent's shared propagation and
        # unmounting $TARGET/dev can unmount the live /dev/pts
        mount --make-rslave "$TARGET/$d" 2>/dev/null || true
    done
    if [ ! -s "$TARGET/etc/resolv.conf" ]; then
        cp /etc/resolv.conf "$TARGET/etc/resolv.conf" 2>/dev/null || true
    fi
}

umount_pseudo() {
    sync
    for d in run sys proc dev; do
        mountpoint -q "$TARGET/$d" && umount -R -f "$TARGET/$d" 2>/dev/null
    done
}

tchroot() {
    chroot "$TARGET" /bin/sh -c "$1" >>"$LOG" 2>&1
}

# Same, but the output also goes to the console as it happens. `apk add` prints
# "(%d/%d) Installing <pkg>" per package, and with plain tchroot that progress
# only ever reached the log -- minutes of silence between "apk add (attempt 1)"
# and the next step looked like a hang.
tchroot_stream() {
    _tf="$TARGET/tmp/.tstream.$$"
    if ! mkfifo "$_tf" 2>/dev/null; then
        tchroot "$1"
        return $?
    fi
    tee -a "$LOG" <"$_tf" &
    _tp=$!
    chroot "$TARGET" /bin/sh -c "$1" >"$_tf" 2>&1
    _rc=$?
    wait "$_tp" 2>/dev/null
    rm -f "$_tf"
    return $_rc
}

# set_password <user> <password>
# chpasswd inside the chroot writes the SHA-512 hash nowhere (both /etc/passwd
# and /etc/shadow end up with the "x" placeholder, which makes login impossible),
# so generate the hash here and put it into the shadow field directly.
set_password() {
    _u=$1
    _pw=$2
    [ -n "$_pw" ] || return 0
    _salt=$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')
    # -stdin: a password in argv is visible in `ps` to every user on the box
    _hash=$(printf '%s\n' "$_pw" | openssl passwd -6 -salt "$_salt" -stdin 2>>"$LOG")
    if [ -z "$_hash" ]; then
        warn "could not hash the password for $_u (openssl passwd failed)"
        return 1
    fi
    if awk -F: -v u="$_u" -v h="$_hash" 'BEGIN{OFS=":"} $1==u{$2=h; done=1} {print} END{exit !done}' \
        "$TARGET/etc/shadow" >"$TARGET/etc/shadow.new" 2>>"$LOG"; then
        cat "$TARGET/etc/shadow.new" >"$TARGET/etc/shadow"
        rm -f "$TARGET/etc/shadow.new"
        info "password set for $_u"
    else
        rm -f "$TARGET/etc/shadow.new"
        warn "user $_u not found in /etc/shadow"
        return 1
    fi
}

# same, but keeps stdout -- for values that have to be captured
tchroot_out() {
    chroot "$TARGET" /bin/sh -c "$1" 2>>"$LOG"
}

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

setup_zram() {
    [ "$ZRAM" = yes ] || return 0
    # dinit-chimera 0.99.25 (what the repositories ship) passes the size
    # straight to /sys/block/zram0/disksize: memory suffixes work ("2G"), but
    # the S-expression arithmetic documented in master ("(/ ram 4)") does not
    # -- it fails with "could not write '(/ ram 4)' to 'disksize': Invalid
    # argument". So the fraction is resolved here, against the RAM of the
    # machine we are installing on.
    _memkb=$(awk '/^MemTotal:/{print $2}' /proc/meminfo)
    _zmb=$(( ${_memkb:-0} / ${ZRAM_FRAC:-4} / 1024 ))
    [ "$_zmb" -ge 256 ] || _zmb=256
    msg "Configuring zram swap (${_zmb}M, zstd)"
    mkdir -p "$TARGET/etc/dinit-zram.d"
    # the drop-in directory allows more than one instance (zram0, zram1) and is
    # what chimera-suckless uses; the single-file form also works
    cat >"$TARGET/etc/dinit-zram.d/zram0.conf" <<EOF
# written by chimera-install
# resolved at install time from the machine RAM (MemTotal/ZRAM_FRAC).
# dinit-chimera 0.99.25 wants a plain value here; newer releases also accept
# an expression such as size = (/ ram 4).
[zram0]
size = ${_zmb}M
algorithm = zstd
EOF
    info "wrote /etc/dinit-zram.d/zram0.conf"
    mkdir -p "$TARGET/etc/sysctl.d"
    cat >"$TARGET/etc/sysctl.d/60-zram.conf" <<EOF
# written by chimera-install: swap out early, zram is cheap (compressed RAM)
vm.swappiness = 100
EOF
    # dinit-chimera's zram-device is an instance template: its command line is
    # "/usr/lib/dinit.d/early/scripts/zram.sh start $1", and per dinit-service(5)
    # the argument after '@' is substituted for $1. Enabling it *without* an
    # instance makes dinit abort the boot with "missing value in argument
    # substitution", so the instance name is part of the service name.
    # The script also loads the zram module before calling the helper.
    enable_service "zram-device@zram0"
    # the helper only creates the device and runs mkswap, the generic swap
    # unit in fstab is what activates it
}

write_fstab() {
    msg "Generating /etc/fstab"
    _u=$(blkid -s UUID -o value "$ROOT_DEV")
    {
        printf '# written by chimera-install\n'
        printf '# <file system> <dir> <type> <options> <dump> <pass>\n'
        printf 'UUID=%s / ext4 defaults 0 1\n' "$_u"
        if [ -n "$BOOT_PART" ]; then
            printf 'UUID=%s /boot ext4 defaults 0 2\n' "$(blkid -s UUID -o value "$BOOT_PART")"
        fi
        # The ESP has to be mounted at boot or the running system sees an empty
        # /boot: the kernel package writes vmlinuz/initramfs there, gen-systemd-boot
        # looks for the ESP there, and a silent miss means an unbootable upgrade.
        if [ -n "$ESP_PART" ]; then
            if [ "$ESP_IS_BOOT" = 1 ]; then
                printf 'UUID=%s /boot vfat umask=0077,shortname=winnt 0 2\n' "$(blkid -s UUID -o value "$ESP_PART")"
            else
                printf 'UUID=%s /boot/efi vfat umask=0077,shortname=winnt 0 2\n' "$(blkid -s UUID -o value "$ESP_PART")"
            fi
        fi
        if [ -n "$SWAP_PART" ]; then
            printf 'UUID=%s none swap defaults 0 0\n' "$(blkid -s UUID -o value "$SWAP_PART")"
        fi
        if [ "$ZRAM" = yes ]; then
            printf '/dev/zram0 none swap defaults,pri=100 0 0\n'
        fi
    } >"$TARGET/etc/fstab"
    cat "$TARGET/etc/fstab" >>"$LOG"
}

write_crypttab() {
    [ "$FDE" = yes ] || return 0
    msg "Writing /etc/crypttab"
    # Both flags are needed, for different initramfs generators:
    #   x-initrd.attach -- booster's convention (unlock this volume in the image)
    #   initramfs       -- cryptsetup-scripts-initramfs-tools' convention; without
    #                      it the rescue image ships no /cryptroot/crypttab at all
    #                      and boots to "(initramfs) ALERT! /dev/mapper/... does
    #                      not exist"
    printf '%s UUID=%s none luks,discard,x-initrd.attach,initramfs\n' "$CRYPT_NAME" \
        "$(blkid -s UUID -o value "$ROOT_PART")" >"$TARGET/etc/crypttab"
    cat "$TARGET/etc/crypttab" >>"$LOG"
}

# ---------------------------------------------------------------------------
# CPU microcode
# ---------------------------------------------------------------------------
# Chimera ships `ucode-amd` / `ucode-intel`; the initramfs-tools hooks in
# `ucode-*-initramfs-tools` put the early load into the initramfs. Booster has
# no such hook, so the `-full` cpio image is chained in front of the booster
# image by the bootloader instead (that is what the handbook suggests for
# bootloaders that prefer full cpio images).
setup_microcode() {
    case $INITRAMFS in
        initramfs-tools)
            _uc=""
            grep -q 'AuthenticAMD' /proc/cpuinfo && _uc=ucode-amd-initramfs-tools
            grep -q 'GenuineIntel' /proc/cpuinfo && _uc=ucode-intel-initramfs-tools
            [ -n "$_uc" ] || return 0
            tchroot "apk add $_uc" && info "microcode: $_uc (initramfs-tools hook)" ||
                warn "could not install $_uc"
            ;;
        booster)
            _uc=""
            grep -q 'AuthenticAMD' /proc/cpuinfo && _uc=ucode-amd-full
            grep -q 'GenuineIntel' /proc/cpuinfo && _uc=ucode-intel-full
            [ -n "$_uc" ] || return 0
            _try=1
            while [ "$_try" -le 3 ]; do
                tchroot "apk add $_uc" && break
                warn "$_uc did not install (attempt $_try/3)"
                sleep 10
                _try=$((_try + 1))
            done
            tchroot "apk info -e $_uc" >/dev/null 2>&1 ||
                { warn "microcode package $_uc is NOT installed; run apk add $_uc later"; return 0; }
            UCODE_IMG=$(tchroot_out "ls -1 /boot/*ucode*.img 2>/dev/null | head -1" | tr -d '\r')
            if [ -n "$UCODE_IMG" ]; then
                info "microcode: $UCODE_IMG (chained before the initramfs)"
            else
                warn "microcode package installed but no cpio image found in /boot"
            fi
            ;;
    esac
}

# ---------------------------------------------------------------------------
# initramfs
# ---------------------------------------------------------------------------
build_booster() {
    # booster is not packaged in Chimera, but it IS in the prebuilt overlay: a
    # package beats a `go build` in the target, which drags in the whole Go
    # toolchain and takes minutes for an 8 MB binary
    _booster_ready=no
    if [ -n "$PREBUILT_REPO" ]; then
        msg "Installing booster from the prebuilt repository"
        # a chave precisa estar aqui: o passo do stack só roda depois
        prebuilt_install_key
        if prebuilt_add "booster" "$(prebuilt_base)" "$_PB_TRUST"; then
            _booster_ready=yes
        else
            warn "booster is not in the prebuilt repository; building it from source"
        fi
    fi
    if [ "$_booster_ready" = no ]; then
    msg "Building Booster from source (takes a few minutes)"

    tchroot "apk add go git" || die "could not install the Go toolchain"

    tchroot "rm -rf /var/tmp/booster"
    tchroot "git clone --depth 1 https://github.com/anatol/booster /var/tmp/booster" ||
        die "could not clone booster"
    tchroot "cd /var/tmp/booster/generator && CGO_ENABLED=0 go build -trimpath -mod=mod -o /var/tmp/booster/booster-bin" ||
        die "booster generator build failed"
    tchroot "cd /var/tmp/booster/init && CGO_ENABLED=0 go build -trimpath -mod=mod -o /var/tmp/booster/init-bin" ||
        die "booster init build failed"
    tchroot "install -Dm755 /var/tmp/booster/booster-bin /usr/bin/booster" || die "install failed"
    tchroot "install -Dm755 /var/tmp/booster/init-bin /usr/lib/booster/init" || die "install failed"
    tchroot "rm -rf /var/tmp/booster"
    fi

    cat >"$TARGET/etc/booster.yaml" <<EOF
# written by chimera-install
compression: zstd
# Neither ext4 nor the storage driver are discovered reliably when the image is
# generated inside a chroot whose /proc belongs to the live system: the root
# device never appears, booster waits for it forever (mount_timeout defaults to
# "wait for ever") and the boot is silent -- no panic, no message, no serial
# output. With a LUKS root the crypttab path happened to load the storage
# modules, which is why only unencrypted installs hung. Force-load the drivers
# for the media this installer writes to.
modules_force_load: ext4,virtio_pci,virtio_blk,nvme,ahci,sd_mod,usb_storage
# load the console keymap (see /etc/vconsole.conf) before the LUKS prompt
vconsole: true
EOF

    _kver=$(tchroot_out "ls -1 /usr/lib/modules" | tail -1 | tr -d '\r')
    [ -n "$_kver" ] || die "could not determine the installed kernel version"

    # Chimera's kernel package keeps a pristine copy of the module tree in
    # <modules>/apk-dist; booster indexes the whole directory and the duplicate
    # names make it lose the modules.dep entries. Move it aside temporarily.
    _moddir="$TARGET/usr/lib/modules/$_kver"
    _hidden=0
    if [ -d "$_moddir/apk-dist" ]; then
        mv "$_moddir/apk-dist" "$TARGET/var/tmp/apk-dist.booster-bak" ||
            die "could not move apk-dist aside"
        _hidden=1
    fi
    KVER=$_kver
    # decide the rescue path BEFORE the booster image name is chosen: with
    # BOOT_FALLBACK=yes the booster image is booster-<kver>.img, and if this
    # check flipped BOOT_FALLBACK to no later (no cryptroot hook) the bootloader
    # would then look for initrd.img-<kver> -- an image that may not exist, or
    # the initramfs-tools one -- leaving the booster image orphaned
    ensure_fallback_initrd
    _img=/boot/$(initramfs_image_name)
    tchroot "booster build --force --kernel-version '$_kver' $_img"
    _rc=$?
    if [ "$_hidden" = 1 ]; then
        mv "$TARGET/var/tmp/apk-dist.booster-bak" "$_moddir/apk-dist"
    fi
    [ "$_rc" = 0 ] || die "booster build failed (see $LOG)"
    [ -f "$TARGET$_img" ] || die "booster produced no image"
    info "booster image: $_img ($(du -h "$TARGET$_img" | cut -f1))"

    if [ "$DKEEP" = 0 ]; then
        tchroot "apk del go" || warn "could not remove the Go toolchain"
    fi
}

build_initramfs_tools() {
    msg "Generating the initramfs with initramfs-tools"
    if [ "$FDE" = yes ]; then
        tchroot "apk add cryptsetup-scripts-initramfs-tools" ||
            warn "cryptsetup-scripts-initramfs-tools could not be installed"
        # KEYMAP=y makes the initramfs carry the console keymap, so the
        # passphrase prompt honours the configured keyboard
        if [ -f "$TARGET/etc/initramfs-tools/initramfs.conf" ]; then
            sed_inplace "$TARGET/etc/initramfs-tools/initramfs.conf" 's/^KEYMAP=.*/KEYMAP=y/'
        else
            printf 'KEYMAP=y\n' >>"$TARGET/etc/initramfs-tools/initramfs.conf"
        fi
    fi
    tchroot "update-initramfs -c -k all" || die "update-initramfs failed"
    KVER=$(tchroot_out "ls -1 /usr/lib/modules" | tail -1 | tr -d '\r')
    info "initramfs: initrd.img-$KVER"
}

initramfs_image_name() {
    # With a fallback, /boot/initrd.img-<kver> belongs to initramfs-tools and the
    # booster image needs its own name; without one, the booster image takes the
    # standard name so Chimera's own gen-systemd-boot/update-grub entries point
    # at it and nothing else has to be maintained.
    if [ "$INITRAMFS" = booster ] && [ "$BOOT_FALLBACK" = yes ]; then
        printf 'booster-%s.img' "$KVER"
    else
        printf 'initrd.img-%s' "$KVER"
    fi
}

# the initramfs-tools image, i.e. the rescue path
fallback_initrd_name() {
    printf 'initrd.img-%s' "$KVER"
}

# A fallback entry is only useful if it can actually unlock the root, so the
# cryptsetup hook and the console keymap have to be inside that image too.
ensure_fallback_initrd() {
    [ "$INITRAMFS" = booster ] || return 0
    [ "$BOOT_FALLBACK" = yes ] || return 0
    msg "Preparing the initramfs-tools fallback image"
    if [ "$FDE" = yes ]; then
        tchroot "apk add cryptsetup-scripts-initramfs-tools" ||
            warn "cryptsetup-scripts-initramfs-tools could not be installed"
        # without this hook the rescue image boots but cannot open the root, and
        # drops to "(initramfs)" with "ALERT! /dev/mapper/... does not exist"
        if tchroot "[ -e /usr/share/initramfs-tools/hooks/cryptroot ]"; then
            info "cryptroot hook present"
        else
            warn "no cryptroot hook: the initramfs-tools image would NOT unlock $CRYPT_NAME"
            warn "falling back to booster-only (no rescue entry)"
            BOOT_FALLBACK=no
            return 0
        fi
    fi
    if [ -f "$TARGET/etc/initramfs-tools/initramfs.conf" ]; then
        sed_inplace "$TARGET/etc/initramfs-tools/initramfs.conf" 's/^KEYMAP=.*/KEYMAP=y/'
    else
        mkdir -p "$TARGET/etc/initramfs-tools"
        printf 'KEYMAP=y\n' >>"$TARGET/etc/initramfs-tools/initramfs.conf"
    fi
    # always rebuild: the image may predate the cryptroot hook or the crypttab
    tchroot "update-initramfs -c -k '$KVER'" || warn "update-initramfs (fallback) failed"
    if [ -f "$TARGET/boot/$(fallback_initrd_name)" ]; then
        info "fallback initramfs: /boot/$(fallback_initrd_name) ($(du -h "$TARGET/boot/$(fallback_initrd_name)" | cut -f1))"
    else
        warn "no fallback initramfs was produced; the system boots booster only"
    fi
}

kernel_cmdline() {
    if [ "$FDE" = yes ]; then
        # booster's documented pairing for a crypttab/x-initrd.attach volume:
        # root= points at the mapper, the unlock spec comes from /etc/crypttab
        _cl="root=/dev/mapper/$CRYPT_NAME rw loglevel=4"
    else
        _cl="root=UUID=$(blkid -s UUID -o value "$ROOT_DEV") rw loglevel=4"
    fi
    [ "$GRUB_SERIAL" = yes ] && _cl="$_cl console=tty0 console=ttyS0,115200"
    # a pinned mode: wlr-randr handles this at runtime, video= makes it survive
    # the boot
    [ -n "${SCREEN_MODE:-}" ] && _cl="$_cl video=$SCREEN_MODE"
    # escape hatch for anything the wizard does not model:
    #   KERNEL_EXTRA=video=HDMI-A-1:1920x1080@60
    [ -n "${KERNEL_EXTRA:-}" ] && _cl="$_cl $KERNEL_EXTRA"
    printf '%s' "$_cl"
}

# ---------------------------------------------------------------------------
# bootloaders
# ---------------------------------------------------------------------------
install_grub() {
    msg "Installing GRUB"

    cat >"$TARGET/etc/default/grub" <<EOF
# written by chimera-install
GRUB_DEFAULT=0
GRUB_TIMEOUT=3
GRUB_DISTRIBUTOR="Chimera Linux"
GRUB_CMDLINE_LINUX="$(kernel_cmdline)"
GRUB_CMDLINE_LINUX_DEFAULT=""
EOF
    if [ "$GRUB_SERIAL" = yes ]; then
        cat >>"$TARGET/etc/default/grub" <<'EOF'
GRUB_TERMINAL="console serial"
GRUB_SERIAL_COMMAND="serial --unit=0 --speed=115200"
EOF
    else
        echo 'GRUB_TERMINAL_OUTPUT="console"' >>"$TARGET/etc/default/grub"
    fi

    if [ "$FIRMWARE" = uefi ]; then
        # without EFI variables (live system booted in BIOS mode) GRUB cannot
        # write a firmware entry; install to the removable fallback path so the
        # firmware still finds it
        _grub_extra=""
        [ "$HAVE_EFIVARS" = 1 ] || _grub_extra="--no-nvram --removable"
        tchroot "grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=chimera --recheck $_grub_extra" ||
            die "grub-install (EFI) failed"
        tchroot "[ -f /boot/efi/EFI/BOOT/BOOTX64.EFI ] || cp /boot/efi/EFI/chimera/grubx64.efi /boot/efi/EFI/BOOT/BOOTX64.EFI" ||
            true
    else
        tchroot "grub-install --target=i386-pc --recheck $DISK" ||
            die "grub-install (BIOS) failed"
    fi

    if [ "$INITRAMFS" = booster ]; then
        # GRUB does not know about booster images, add a dedicated entry.
        # The kernel and the image live on /boot, so point GRUB there.
        if [ -n "$BOOT_PART" ]; then
            _grubroot=$(blkid -s UUID -o value "$BOOT_PART")
        else
            _grubroot=$(blkid -s UUID -o value "$ROOT_DEV")
        fi
        # when /boot is its own partition, search --set=root lands on that
        # partition and the paths have no /boot prefix; otherwise they are under
        # /boot of the root filesystem
        if [ -n "$BOOT_PART" ]; then _grubpfx=""; else _grubpfx="/boot"; fi
        _uc=""
        [ -n "$UCODE_IMG" ] && _uc="$_grubpfx/${UCODE_IMG##*/}"
        {
            printf '#!/bin/sh\nexec tail -n +3 \$0\n'
            printf 'menuentry "Chimera Linux (%s, booster)" {\n' "$KERNEL"
            printf '    load_video\n    insmod gzio\n    insmod part_gpt\n    insmod ext2\n'
            printf '    search --no-floppy --fs-uuid --set=root %s\n' "$_grubroot"
            printf '    linux %s/vmlinuz-%s %s\n' "$_grubpfx" "$KVER" "$(kernel_cmdline)"
            # initrd takes the microcode cpio and the image as separate files
            printf '    initrd %s%s/%s\n' "${_uc:+$_uc }" "$_grubpfx" "$(initramfs_image_name)"
            printf '}\n'
            if [ "$BOOT_FALLBACK" = yes ]; then
                printf 'menuentry "Chimera Linux (%s, initramfs-tools fallback)" {\n' "$KERNEL"
                printf '    load_video\n    insmod gzio\n    insmod part_gpt\n    insmod ext2\n'
                printf '    search --no-floppy --fs-uuid --set=root %s\n' "$_grubroot"
                printf '    linux %s/vmlinuz-%s %s\n' "$_grubpfx" "$KVER" "$(kernel_cmdline)"
                printf '    initrd %s%s/%s\n' "${_uc:+$_uc }" "$_grubpfx" "$(fallback_initrd_name)"
                printf '}\n'
            fi
        } >"$TARGET/etc/grub.d/40_custom"
        chmod 755 "$TARGET/etc/grub.d/40_custom"
        echo 'GRUB_DEFAULT="Chimera Linux ('"$KERNEL"', booster)"' >>"$TARGET/etc/default/grub"
        [ -n "$UCODE_IMG" ] && info "GRUB will chain ${UCODE_IMG} before the booster image"
    fi

    tchroot "update-grub" || die "update-grub failed"
    _cfg="$TARGET/boot/grub/grub.cfg"
    [ -f "$_cfg" ] || die "no grub.cfg was generated"
    grep -q 'initrd' "$_cfg" || die "grub.cfg has no initrd entry"
    info "grub.cfg written ($(grep -c menuentry "$_cfg") menu entries)"
}

install_systemd_boot() {
    msg "Installing systemd-boot on the ESP"
    # /boot is the ESP in this layout
    _bootctl_extra=""
    [ "$HAVE_EFIVARS" = 1 ] || _bootctl_extra="--no-variables"
    tchroot "bootctl --esp-path=/boot install $_bootctl_extra" ||
        tchroot "bootctl --esp-path=/boot install" ||
        die "bootctl install failed"

    if [ "$BOOT_FALLBACK" = yes ]; then
        # exact id: the glob form is not reliably honoured, and a wrong default
        # silently falls through to the first entry (the rescue one)
        _def="00-booster-$KVER"
    else
        # gen-systemd-boot writes chimera-<kver>.conf, and "default" is a glob
        # matched against the entry id, so "chimera.conf" never matched
        _def="chimera-*.conf"
    fi
    cat >"$TARGET/boot/loader/loader.conf" <<EOF
default $_def
timeout 3
console-mode max
editor no
EOF
    # Chimera ships gen-systemd-boot and a kernel.d hook (99-gen-systemd-boot.sh)
    # that re-runs it on every kernel change. Because the booster image is named
    # /boot/initrd.img-<kver> like initramfs-tools does, its generated entries
    # point at it without any extra work -- so no hand written entries here.
    mkdir -p "$TARGET/etc/default"
    cat >"$TARGET/etc/default/systemd-boot" <<EOF
# written by chimera-install
SD_BOOT_OS_TITLE="Chimera Linux"
SD_BOOT_CMDLINE="$(kernel_cmdline)"
EOF
    printf '%s\n' "$(kernel_cmdline)" >"$TARGET/etc/default/systemd-boot-cmdline"
    tchroot "gen-systemd-boot" || die "gen-systemd-boot failed"
    _n=$(ls "$TARGET/boot/loader/entries" 2>/dev/null | wc -l)
    [ "$_n" -gt 0 ] || die "gen-systemd-boot produced no entries"
    info "gen-systemd-boot wrote $_n loader entries (initramfs-tools = fallback)"

    if [ "$BOOT_FALLBACK" = yes ]; then
        # The generated chimera-<kver>.conf entries point at /initrd.img-<kver>
        # (initramfs-tools, the rescue path). The booster entry is written here
        # with a name that does not match ${SD_BOOT_ENTRY_TOKEN}-*, because
        # gen-systemd-boot deletes exactly those on every kernel change.
        mkdir -p "$TARGET/boot/loader/entries"
        cat >"$TARGET/boot/loader/entries/00-booster-$KVER.conf" <<EOF
title   Chimera Linux ($KERNEL, booster)
linux   /vmlinuz-$KVER
${UCODE_IMG:+initrd  /${UCODE_IMG##*/}
}initrd  /$(initramfs_image_name)
options $(kernel_cmdline)
EOF
        info "primary entry: 00-booster-$KVER.conf"
        info "fallback entry: chimera-$KVER.conf (initramfs-tools)"
    fi

    if [ "$SECUREBOOT" = yes ]; then
        sign_efi_files "/boot/EFI/systemd/systemd-bootx64.efi" "/boot/EFI/BOOT/BOOTX64.EFI"
    fi
}

# The kernel package keeps its boot files in /usr/lib/modules/<kver>/boot and
# base-kernel rsyncs them to /boot. Build the UKI from the copy inside the
# encrypted root: the one on the ESP is only a duplicate, and sbctl verify flags
# it as an unsigned EFI binary.
kernel_image() {
    _ki="/usr/lib/modules/$1/boot/vmlinuz-$1"
    [ -f "$TARGET$_ki" ] || _ki="/boot/vmlinuz-$1"
    printf '%s' "$_ki"
}


# Drop the duplicated kernel/initrd from the ESP once the image that embeds them
# exists: with EFISTUB/UKI nothing boots /boot/vmlinuz-* any more, sbctl verify
# reports it as an unsigned EFI binary, and it is kernel bytes in the clear on a
# partition that is not encrypted. The refresh hook rebuilds from
# /usr/lib/modules, so the copy is never needed again.
drop_raw_boot_files() {
    _kver=$1
    rm -f "$TARGET/boot/vmlinuz-$_kver" 2>/dev/null || true
    if [ "$BOOT_FALLBACK" = no ]; then
        rm -f "$TARGET/boot/initrd.img-$_kver" 2>/dev/null || true
    fi
}

install_uki() {
    msg "Building a unified kernel image"
    _cmdline=$(kernel_cmdline)
    mkdir -p "$TARGET/boot/EFI/Linux"
    # systemd-boot lists EFI/Linux/*.efi in filename order, so the primary image
    # sorts first (00-) and the rescue image after it
    if [ "$BOOT_FALLBACK" = yes ]; then
        _out="/boot/EFI/Linux/00-booster-$KVER.efi"
    else
        _out="/boot/EFI/Linux/chimera-$KVER.efi"
    fi
    _uc_arg=""
    [ -n "$UCODE_IMG" ] && _uc_arg="--microcode $UCODE_IMG"
    # sign the image as it is built: sbctl only records paths, and an unsigned
    # UKI is refused by the firmware after the next kernel upgrade
    # ukify cannot sign here: it shells out to sbsign, and Chimera packages
    # neither sbsigntools nor sbsign (404 in main and in user). Passing
    # --secureboot-* only moves the failure one step later:
    #   "Tool sbsign not installed! ValueError: sbsign, required for signing"
    # The image is therefore built unsigned and signed by sign_efi_files(),
    # which calls sbctl sign -- sbctl does the PE signing itself.
    _sb_arg=""
    tchroot "ukify build --linux $(kernel_image $KVER) --initrd /boot/$(initramfs_image_name) $_uc_arg $_sb_arg --cmdline '$_cmdline' --uname '$KVER' --output $_out" ||
        die "ukify failed"
    [ -f "$TARGET$_out" ] || die "no UKI was produced"
    info "UKI: $_out ($(du -h "$TARGET$_out" | cut -f1))"

    if [ "$BOOT_FALLBACK" = yes ]; then
        _fout="/boot/EFI/Linux/chimera-fallback-$KVER.efi"
        tchroot "ukify build --linux $(kernel_image $KVER) --initrd /boot/$(fallback_initrd_name) $_uc_arg $_sb_arg --cmdline '$_cmdline' --uname '$KVER' --output $_fout" ||
            warn "could not build the fallback UKI"
        if [ -f "$TARGET$_fout" ]; then
            info "fallback UKI: $_fout ($(du -h "$TARGET$_fout" | cut -f1))"
            [ "$SECUREBOOT" = yes ] &&
                { tchroot "sbctl sign -s '$_fout'" || warn "could not sign the fallback UKI"; }
        fi
    fi

    _bootctl_extra=""
    [ "$HAVE_EFIVARS" = 1 ] || _bootctl_extra="--no-variables"
    tchroot "bootctl --esp-path=/boot install $_bootctl_extra" ||
        tchroot "bootctl --esp-path=/boot install" ||
        die "bootctl install failed"
    if [ "$BOOT_FALLBACK" = yes ]; then
        _def="00-booster-*"
    else
        _def=""
    fi
    cat >"$TARGET/boot/loader/loader.conf" <<EOF
${_def:+default $_def
}timeout 3
console-mode max
editor no
EOF

    _espnum=$(printf '%s' "$ESP_PART" | sed 's/.*[^0-9]//')
    # The EFI load option needs single backslashes: \EFI\Linux\file.efi.
    _entry="\EFI\Linux\$(basename "$_out")"
    tchroot "efibootmgr -q -c -d '$DISK' -p '$_espnum' -L 'Chimera Linux' -l '$_entry'" 2>/dev/null ||
        warn "could not add a firmware boot entry (do it later with efibootmgr)"

    if [ "$SECUREBOOT" = yes ]; then
        sign_efi_files "$_out" "/boot/EFI/systemd/systemd-bootx64.efi" "/boot/EFI/BOOT/BOOTX64.EFI"
    fi
    drop_raw_boot_files "$KVER"
}

# Pure EFI stub: the firmware loads the unified kernel image itself, with no
# bootloader and no menu in between. The ESP holds nothing but signed images, so
# the root can stay 100% encrypted -- there is no unencrypted /boot to protect.
# Fixed file names (chimera.efi / chimera-rescue.efi) keep the NVRAM entry
# stable across kernel updates: the image is replaced in place.
install_efistub() {
    msg "Installing EFI stub + unified kernel image (no bootloader)"
    mkdir -p "$TARGET/boot/EFI/Linux" "$TARGET/boot/EFI/BOOT"

    _cmdline=$(kernel_cmdline)
    _uc_arg=""
    [ -n "$UCODE_IMG" ] && _uc_arg="--microcode $UCODE_IMG"
    # ukify cannot sign here: it shells out to sbsign, and Chimera packages
    # neither sbsigntools nor sbsign (404 in main and in user). Passing
    # --secureboot-* only moves the failure one step later:
    #   "Tool sbsign not installed! ValueError: sbsign, required for signing"
    # The image is therefore built unsigned and signed by sign_efi_files(),
    # which calls sbctl sign -- sbctl does the PE signing itself.
    _sb_arg=""

    # Two-phase: phase 1 has only the initramfs-tools image (booster is built by
    # finish-chimera-setup.sh after the first boot), so the temporary UKI must
    # use that one. Building it with booster-<kver>.img fails with
    # FileNotFoundError from ukify -- that is what the two-phase test hit.
    if [ "$TWO_PHASE" = yes ]; then
        _initrd="/boot/$(fallback_initrd_name)"
        info "two-phase: temporary UKI built on $(fallback_initrd_name)"
    else
        _initrd="/boot/$(initramfs_image_name)"
    fi
    [ -f "$TARGET$_initrd" ] || die "initramfs image $_initrd is missing"

    _primary=/boot/EFI/Linux/chimera.efi
    # Build to a temporary name, sign it, then move it into place: without a
    # bootloader there is no menu to catch a half-written image, and ukify
    # writing straight to the path the NVRAM points at means a power cut leaves
    # an unbootable machine. The previous image is kept as .prev. The temporary
    # keeps the .efi suffix because sbctl only signs *.efi.
    _tmp=/boot/EFI/Linux/chimera.tmp.efi
    rm -f "$TARGET$_tmp"
    tchroot "ukify build --linux $(kernel_image $KVER) --initrd $_initrd $_uc_arg $_sb_arg --cmdline '$_cmdline' --uname '$KVER' --output $_tmp" ||
        die "ukify failed"
    [ -f "$TARGET$_tmp" ] || die "no UKI was produced"
    [ -f "$TARGET$_primary" ] && cp -f "$TARGET$_primary" "$TARGET$_primary.prev" 2>/dev/null
    # the rename is atomic, so the boot path never sees a partial image; sign the
    # FINAL path afterwards. Signing the temporary name first and then "adding"
    # the final one did nothing: sbctl returns ErrAlreadySigned before it writes
    # the database, so list-files kept a path that no longer existed.
    mv -f "$TARGET$_tmp" "$TARGET$_primary" || die "could not move the UKI into place"
    sync
    if [ "$SECUREBOOT" = yes ]; then
        tchroot "sbctl sign -s '$_primary'" || warn "could not sign the UKI"
        if tchroot_out "sbctl verify --json '$_primary'" | grep -q '"is_signed": *1'; then
            info "UKI signed and verified"
        else
            warn "sbctl verify did not confirm the signature on the UKI"
        fi
    fi
    info "UKI: $_primary ($(du -h "$TARGET$_primary" | cut -f1))"
    [ -f "$TARGET$_primary.prev" ] && info "previous UKI kept as chimera.efi.prev"

    if [ "$BOOT_FALLBACK" = yes ]; then
        _rescue=/boot/EFI/Linux/chimera-rescue.efi
        tchroot "ukify build --linux $(kernel_image $KVER) --initrd /boot/$(fallback_initrd_name) $_uc_arg $_sb_arg --cmdline '$_cmdline' --uname '$KVER' --output $_rescue" ||
            warn "could not build the rescue UKI"
        if [ -f "$TARGET$_rescue" ]; then
            info "rescue UKI: $_rescue ($(du -h "$TARGET$_rescue" | cut -f1))"
            # the rescue image is the one the user is promised when something
            # goes wrong: with Secure Boot it is refused by the firmware unless
            # it is signed too
            if [ "$SECUREBOOT" = yes ]; then
                tchroot "sbctl sign -s '$_rescue'" ||
                    warn "could not sign the rescue UKI"
            fi
        fi
    fi

    # The removable-media path is what the firmware tries when there is no NVRAM
    # entry (or after a CMOS reset). It has to be the same signed image.
    cp "$TARGET$_primary" "$TARGET/boot/EFI/BOOT/BOOTX64.EFI" ||
        warn "could not write the removable fallback path"

    if [ "$HAVE_EFIVARS" = 1 ]; then
        _espnum=$(printf '%s' "$ESP_PART" | sed 's/.*[^0-9]//')
        # efibootmgr prepends every new entry to BootOrder, so the entry that
        # should boot first is created last
        for _pair in "Chimera Linux rescue|/boot/EFI/Linux/chimera-rescue.efi" \
                     "Chimera Linux|/boot/EFI/Linux/chimera.efi"; do
            _label=${_pair%%|*}
            _path=${_pair#*|}
            [ -f "$TARGET$_path" ] || continue
            # one backslash per separator, as the EFI load option requires
            _entry=$(printf '%s' "${_path#/boot}" | tr '/' '\\')
            tchroot "efibootmgr -q -c -d '$DISK' -p '$_espnum' -L '$_label' -l '$_entry'" ||
                warn "could not create the firmware entry for $_label"
            info "firmware entry: $_label -> $_entry"
        done
        tchroot "efibootmgr" 2>/dev/null | sed 's/^/    /' || true
    else
        warn "no EFI variables: the firmware will only find EFI/BOOT/BOOTX64.EFI"
        warn "boot the ESP through the firmware menu once, or add the entry later with efibootmgr"
    fi

    if [ "$SECUREBOOT" = yes ]; then
        # ukify signs the image itself; this covers the removable copy
        sign_efi_files "$_primary" "/boot/EFI/BOOT/BOOTX64.EFI"
    fi
    # the UKI embeds kernel, initrd and microcode: the raw copies only add an
    # unsigned EFI binary to an unencrypted partition
    drop_raw_boot_files "$KVER"
}

sbctl_ensure_keys() {
    # note for whoever wonders why ukify gets no signing arguments: see the
    # comment in install_uki()
    # Called before the UKIs are built, so ukify can embed the signature. Without
    # this the keys only appeared inside sign_efi_files(), which runs after the
    # build, and ukify died on a missing private key.
    [ "$SECUREBOOT" = yes ] || return 0
    [ -f "$TARGET/var/lib/sbctl/keys/db/db.key" ] && return 0
    msg "Creating sbctl keys"
    # Keys are only created here. Enrolling them happens in sign_efi_files()
    # right before signing (single phase) or in finish-chimera-setup.sh
    # (two-phase): enrolling at this point left the machine with the keys in
    # NVRAM while phase 1's own unsigned live media could no longer boot if the
    # rest of the install failed.
    tchroot "sbctl create-keys" || warn "sbctl create-keys failed"
}

sign_efi_files() {
    [ "$SECUREBOOT" = yes ] || return 0
    msg "Signing EFI binaries with sbctl"
    if ! tchroot "sbctl status >/dev/null 2>&1"; then
        info "creating sbctl keys"
        tchroot "sbctl create-keys" || warn "sbctl create-keys failed"
    fi
    if [ "$SBCTL_MS" = yes ]; then
        _enroll="sbctl enroll-keys --microsoft"
    else
        _enroll="sbctl enroll-keys"
    fi
    # sbctl prints "Setup Mode:" + tab + an icon + "Enabled" (capital E)
    if tchroot_out "sbctl status" | grep -qi 'setup mode.*enabled'; then
        info "firmware is in setup mode, running: $_enroll"
        # streamed: sbctl's refusal ("Could not find any Microsoft keys",
        # "Operation not permitted") only went to the log, so the summary said
        # "could not enroll keys" with no reason at all
        tchroot_stream "$_enroll" || warn "could not enroll keys (reason above)"
    else
        warn "firmware is not in setup mode; enroll the keys later with:"
        warn "  $_enroll"
    fi
    for _f in "$@"; do
        tchroot "sbctl sign -s '$_f'" || warn "could not sign $_f"
    done
    tchroot "sbctl list-files" || true
}

# Chimera has no kernel-install(8) (no /usr/lib/kernel/install.d, apk v3 has no
# commit hooks), so nothing regenerates the booster image or the UKI when the
# kernel package is upgraded. This helper does it, and a dinit oneshot runs it
# at boot when the image for the installed kernel is missing.
# Two-phase install: everything that needs a compiler is deferred to a script
# the user runs after the first boot. Nothing in the default path compiles any
# more (booster and the compositor are packages), so this is only used when a
# build genuinely needs the machine, and because cbuild refuses to run as root.
write_finish_script() {
    _fh=""
    if [ -n "$USER_NAME" ]; then
        _fh=$(tchroot_out "eval echo ~$USER_NAME" | tr -d '\r')
    fi
    [ -n "$_fh" ] || _fh=/root
    mkdir -p "$TARGET$_fh"
    cat >"$TARGET$_fh/finish-chimera-setup.sh" <<'FSEOF'
#!/bin/sh
# Second phase of the install: build booster, generate the final signed UKI and
# make it the primary boot path. Run as your normal user (it uses doas).
set -eu
msg() { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m==>[x]\033[0m %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" != 0 ] || die "run as a normal user, not root"

msg "1/5 installing the Go toolchain"
# a transient DNS failure while downloading took the whole phase 2 down once;
# the installer retries its own apk transaction for the same reason
apk_retry() {
    _i=1
    while [ "$_i" -le 3 ]; do
        doas apk --interactive=no add "$@" && return 0
        echo "apk add $* failed (attempt $_i/3), retrying in 15s"
        sleep 15
        _i=$((_i + 1))
    done
    return 1
}
apk_retry go git || die "could not install go/git (3 attempts)"

msg "2/5 building booster 0.13"
_tmp=$(mktemp -d)
trap 'rm -rf "$_tmp"' EXIT
git clone --depth 1 --branch 0.13 https://github.com/anatol/booster "$_tmp/booster" ||
    die "clone failed"
( cd "$_tmp/booster" &&
  CGO_ENABLED=0 go build -trimpath -tags libkmod -o "$_tmp/b" ./generator &&
  CGO_ENABLED=0 go build -trimpath -o "$_tmp/i" ./init ) || die "build failed"
doas install -Dm755 "$_tmp/b" /usr/bin/booster
doas install -Dm755 "$_tmp/i" /usr/lib/booster/init

msg "3/5 writing /etc/booster.yaml"
doas tee /etc/booster.yaml >/dev/null <<'YAML'
compression: zstd
# the storage driver has to be forced too: without it booster never sees the
# root device and waits for ever, with no message at all (see the installer)
modules_force_load: ext4,virtio_pci,virtio_blk,nvme,ahci,sd_mod,usb_storage
vconsole: true
YAML

msg "4/5 building the booster image and the UKI"
doas /usr/local/sbin/chimera-kernel-refresh --force || die "kernel refresh failed"

msg "5/5 Secure Boot"
if [ "@SECUREBOOT@" = yes ]; then
    apk_retry sbctl || die "could not install sbctl (3 attempts)"
    doas sbctl create-keys >/dev/null 2>&1 || true
    # enrolling only works while the firmware is in setup mode; doing it after
    # the first boot is fine because that boot used the unsigned stub
    if doas sbctl status 2>/dev/null | grep -qi 'setup mode.*enabled'; then
        if [ "@SBCTL_MS@" = yes ]; then
            doas sbctl enroll-keys --microsoft || die "enroll-keys failed"
        else
            doas sbctl enroll-keys || die "enroll-keys failed"
        fi
    elif doas sbctl status 2>/dev/null | grep -qi 'secure boot.*enabled'; then
        # the usual case when phase 1 enrolled the keys already: setup mode is
        # off *because* our keys are in, and Secure Boot is enforcing
        echo "Secure Boot is already enabled with enrolled keys; nothing to enroll."
    else
        echo "firmware is neither in setup mode nor booting with Secure Boot:"
        echo "  enter setup mode and run: sudo sbctl enroll-keys --microsoft"
    fi
    for f in /boot/EFI/Linux/chimera.efi /boot/EFI/Linux/chimera-rescue.efi \
             /boot/EFI/BOOT/BOOTX64.EFI; do
        [ -e "$f" ] && { doas sbctl sign -s "$f" || die "could not sign $f"; }
    done
    doas sbctl list-files || true
else
    echo "Secure Boot not requested; nothing to sign."
fi

echo
echo "Reboot: the firmware entry 'Chimera Linux' now boots the UKI,"
echo "which runs booster instead of initramfs-tools."
echo "Check with: sudo efibootmgr -v | grep Chimera"
FSEOF
    # the heredoc is quoted, so the two values it needs are patched in here
    sed_inplace "$TARGET$_fh/finish-chimera-setup.sh" \
        -e "s|@SECUREBOOT@|$SECUREBOOT|" \
        -e "s|@SBCTL_MS@|$SBCTL_MS|"
    chmod 755 "$TARGET$_fh/finish-chimera-setup.sh"
    tchroot "chown -R '$USER_NAME' '$_fh'" 2>/dev/null || true
    info "second phase: $_fh/finish-chimera-setup.sh (run it after the first boot)"
}

install_kernel_refresh() {
    [ "$INITRAMFS" = booster ] || [ "$TWO_PHASE" = yes ] || return 0
    msg "Installing the kernel refresh helper"
    # the script body is a quoted heredoc so nothing is expanded while it is
    # written; the values it needs are substituted afterwards
    cat >"$TARGET/usr/local/sbin/chimera-kernel-refresh" <<'KREOF'
#!/bin/sh
# generated by chimera-install
# Rebuild the per-kernel booster image and the boot entries / UKIs.
# Chimera's base-kernel trigger runs every executable in /etc/kernel.d and
# /usr/lib/kernel.d passing the kernel versions that changed, which is what
# /etc/kernel.d/60-uki calls. Manual use:
#     chimera-kernel-refresh [kver...] [--force]
set -u
BOOTLOADER="@BOOTLOADER@"
INITRAMFS_TYPE="@INITRAMFS_TYPE@"
case $INITRAMFS_TYPE in
    boost*) INITRAMFS_TYPE=booster ;;
    initramfs*) INITRAMFS_TYPE=initramfs-tools ;;
    *) echo "chimera-kernel-refresh: unknown INITRAMFS_TYPE '$INITRAMFS_TYPE'" >&2; exit 1 ;;
esac
CMDLINE="@CMDLINE@"
# /etc/kernel/cmdline wins when it exists: it is where the platform tooling looks,
# and it lets the mode (video=) or any other parameter be changed with an editor
# plus 'chimera-kernel-refresh --force', instead of editing this script
[ -s /etc/kernel/cmdline ] && CMDLINE=$(cat /etc/kernel/cmdline)
UCODE="@UCODE@"
# The microcode image can appear after the install (the package may have failed
# to download, or been added later), so look for it again instead of trusting the
# path baked in at install time.
[ -n "$UCODE" ] && [ -f "$UCODE" ] || UCODE=$(ls -1 /boot/*ucode*.img 2>/dev/null | head -1)
FALLBACK="@FALLBACK@"
SECUREBOOT="@SECUREBOOT@"
# ukify cannot sign on Chimera: it needs sbsign, and neither sbsigntools nor
# sbsign is packaged (main and user both 404). Images are built unsigned and
# signed with sbctl, which does the PE signing itself.
SB_ARG=""
sign_uki() {
    [ "$SECUREBOOT" = yes ] || return 0
    command -v sbctl >/dev/null 2>&1 || return 0
    for _f in "$@"; do
        [ -e "$_f" ] || continue
        sbctl sign -s "$_f" >/dev/null 2>&1 || echo "chimera-kernel-refresh: could not sign $_f" >&2
    done
}

sed_inplace() {
    _sf=$1
    shift
    sed "$@" "$_sf" >"$_sf.refresh" && mv "$_sf.refresh" "$_sf"
}

booster_img() {
    if [ "$FALLBACK" = yes ]; then
        echo "/boot/booster-$1.img"
    else
        echo "/boot/initrd.img-$1"
    fi
}

KVER_LIST=""
FORCE=0
for a in "$@"; do
    case $a in
        --force) FORCE=1 ;;
        -*) : ;;
        *) KVER_LIST="$KVER_LIST $a" ;;
    esac
done
[ -n "$KVER_LIST" ] || KVER_LIST=$(ls -1 /usr/lib/modules 2>/dev/null | sort -V)
[ -n "$KVER_LIST" ] || exit 0

build_image() {
    kv=$1
    case $INITRAMFS_TYPE in
        initramfs-tools)
            [ $FORCE = 1 ] || [ ! -e "/boot/initrd.img-$kv" ] || return 0
            update-initramfs -c -k "$kv" || return 1
            ;;
        booster)
            mod=/usr/lib/modules/$kv
            [ -d "$mod" ] || return 0
            img=$(booster_img "$kv")
            [ $FORCE = 1 ] || [ ! -e "$img" ] || {
                # still keep the rescue image fresh
                [ "$FALLBACK" = yes ] && [ ! -e "/boot/initrd.img-$kv" ] &&
                    command -v update-initramfs >/dev/null 2>&1 &&
                    update-initramfs -c -k "$kv"
                return 0
            }
            hid=0
            if [ -d "$mod/apk-dist" ]; then
                mv "$mod/apk-dist" /var/tmp/apk-dist.refresh && hid=1
            fi
            if ! booster build --force --kernel-version "$kv" "$img"; then
                [ $hid = 1 ] && mv /var/tmp/apk-dist.refresh "$mod/apk-dist"
                return 1
            fi
            [ $hid = 1 ] && mv /var/tmp/apk-dist.refresh "$mod/apk-dist"
            echo "chimera-kernel-refresh: booster image $img"
            # the rescue image must exist and be able to unlock the root too
            if [ "$FALLBACK" = yes ] && command -v update-initramfs >/dev/null 2>&1; then
                [ -e "/boot/initrd.img-$kv" ] || update-initramfs -c -k "$kv" ||
                    echo "chimera-kernel-refresh: warning: no fallback initramfs for $kv" >&2
            fi
            ;;
    esac
    return 0
}

entry_file() {
    kv=$1
    f=/boot/loader/entries/00-booster-$kv.conf
    # systemd-boot entries need the plain kernel; restore it from the module
    # tree if a previous EFISTUB/UKI run dropped it from the ESP
    if [ ! -e "/boot/vmlinuz-$kv" ]; then
        [ -f "/usr/lib/modules/$kv/boot/vmlinuz-$kv" ] &&
            cp "/usr/lib/modules/$kv/boot/vmlinuz-$kv" /boot/
    fi
    [ -e "/boot/vmlinuz-$kv" ] || return 1
    mkdir -p /boot/loader/entries
    {
        printf 'title   Chimera Linux (booster)\n'
        printf 'linux   /vmlinuz-%s\n' "$kv"
        [ -n "$UCODE" ] && printf 'initrd  /%s\n' "${UCODE##*/}"
        printf 'initrd  %s\n' "$(booster_img "$kv" | sed 's|^/boot||')"
        printf 'options %s\n' "$CMDLINE"
    } >"$f"
    # keep the default pointing at the booster entry of this kernel
    sed_inplace /boot/loader/loader.conf -e "s|^default .*|default 00-booster-$kv|"
    echo "chimera-kernel-refresh: boot entry $f"
}

build_boot() {
    kv=$1
    # the kernel package keeps its boot files under /usr/lib/modules and
    # base-kernel rsyncs them to /boot; prefer the encrypted copy, because the
    # /boot one is removed once the UKI exists
    kimg="/usr/lib/modules/$kv/boot/vmlinuz-$kv"
    [ -f "$kimg" ] || kimg="/boot/vmlinuz-$kv"
    [ -f "$kimg" ] || return 0
    case $BOOTLOADER in
        uki)
            [ "$FALLBACK" = yes ] && out="/boot/EFI/Linux/00-booster-$kv.efi" ||
                out="/boot/EFI/Linux/chimera-$kv.efi"
            uc=""
            [ -n "$UCODE" ] && [ -f "$UCODE" ] && uc="--microcode $UCODE"
            mkdir -p /boot/EFI/Linux
            ukify build --linux "$kimg" --initrd "$(booster_img "$kv")" $uc $SB_ARG \
                --cmdline "$CMDLINE" --uname "$kv" --output "$out" ||
                return 1
            sign_uki "$out"
            echo "chimera-kernel-refresh: UKI $out"
            if [ "$FALLBACK" = yes ] && [ -e "/boot/initrd.img-$kv" ]; then
                ukify build --linux "$kimg" --initrd "/boot/initrd.img-$kv" $uc $SB_ARG \
                    --cmdline "$CMDLINE" --uname "$kv" \
                    --output "/boot/EFI/Linux/chimera-fallback-$kv.efi" ||
                    echo "chimera-kernel-refresh: warning: fallback UKI failed" >&2
                sign_uki "/boot/EFI/Linux/chimera-fallback-$kv.efi"
            fi
            ;;
        efistub)
            # fixed names: the NVRAM entry never has to change, the image is
            # replaced in place on every kernel update
            mkdir -p /boot/EFI/Linux /boot/EFI/BOOT
            uc=""
            [ -n "$UCODE" ] && [ -f "$UCODE" ] && uc="--microcode $UCODE"
            # temp + sign + move: a crash between here and the copy must not
            # leave the path the firmware boots pointing at a partial file.
            # The suffix has to stay .efi -- sbctl refuses to sign anything else.
            _new=/boot/EFI/Linux/chimera.tmp.efi
            rm -f "$_new"
            ukify build --linux "$kimg" --initrd "$(booster_img "$kv")" $uc $SB_ARG \
                --cmdline "$CMDLINE" --uname "$kv" --output "$_new" || return 1
            # signing happens after the rename (see sign_uki below): sbctl skips
            # the database write when the file is already signed, so signing the
            # temporary name would leave list-files pointing at a dead path
            [ -f /boot/EFI/Linux/chimera.efi ] &&
                cp -f /boot/EFI/Linux/chimera.efi /boot/EFI/Linux/chimera.efi.prev
            mv -f "$_new" /boot/EFI/Linux/chimera.efi || return 1
            sync
            cp /boot/EFI/Linux/chimera.efi /boot/EFI/BOOT/BOOTX64.EFI
            sign_uki /boot/EFI/Linux/chimera.efi /boot/EFI/BOOT/BOOTX64.EFI
            echo "chimera-kernel-refresh: UKI /boot/EFI/Linux/chimera.efi"
            if [ "$FALLBACK" = yes ] && [ -e "/boot/initrd.img-$kv" ]; then
                ukify build --linux "$kimg" --initrd "/boot/initrd.img-$kv" $uc $SB_ARG \
                    --cmdline "$CMDLINE" --uname "$kv" \
                    --output /boot/EFI/Linux/chimera-rescue.efi ||
                    echo "chimera-kernel-refresh: warning: rescue UKI failed" >&2
                sign_uki /boot/EFI/Linux/chimera-rescue.efi
                echo "chimera-kernel-refresh: rescue UKI"
            fi
            ;;
        systemd-boot)
            [ "$FALLBACK" = yes ] && entry_file "$kv"
            # regenerates chimera-<kver>.conf (initramfs-tools = rescue path)
            gen-systemd-boot >/dev/null 2>&1 &&
                echo "chimera-kernel-refresh: systemd-boot entries regenerated"
            ;;
    esac
    # the UKI embeds kernel and initrd: the raw copies would be unsigned EFI
    # binaries (and kernel bytes in the clear) on the ESP
    case $BOOTLOADER in
        uki|efistub)
            rm -f "/boot/vmlinuz-$kv"
            [ "$FALLBACK" = no ] && rm -f "/boot/initrd.img-$kv"
            ;;
    esac
    return 0
}

RC=0
prune_kernels() {
    # Nothing in Chimera removes boot artifacts when a kernel package goes
    # away: the hooks only sweep /boot/initrd.img-* and /usr/lib/modules, so
    # stale booster images, UKIs and loader entries stay forever. On a 1 GiB
    # ESP a handful of 25 MB UKIs is enough to make the next build fail.
    _mods=$(ls -1 /usr/lib/modules 2>/dev/null)
    [ -n "$_mods" ] || return 0          # never prune if the module tree is unreadable
    _run=$(uname -r)
    for _f in /boot/initrd.img-* /boot/booster-*.img; do
        [ -e "$_f" ] || continue
        _k=${_f##*/}
        case $_k in
            initrd.img-*) _k=${_k#initrd.img-} ;;
            booster-*)    _k=${_k#booster-}; _k=${_k%.img} ;;
        esac
        printf '%s\n' "$_mods" | grep -qx "$_k" && continue
        [ "$_k" = "$_run" ] && continue   # never touch the running kernel
        echo "chimera-kernel-refresh: pruning $_k (no /usr/lib/modules/$_k)"
        rm -f "/boot/initrd.img-$_k" "/boot/booster-$_k.img"
        rm -f "/boot/loader/entries/00-booster-$_k.conf" \
              "/boot/loader/entries/chimera-$_k.conf"
        # per-kernel UKIs are named *-<kver>.efi; the plain chimera.efi is the
        # running kernel and does not match this pattern
        for _e in /boot/EFI/Linux/*-"$_k".efi; do
            [ -e "$_e" ] || continue
            rm -f "$_e"
            command -v sbctl >/dev/null 2>&1 && sbctl remove-file "$_e" >/dev/null 2>&1
            echo "chimera-kernel-refresh: pruned $_e"
        done
    done
    return 0
}

prune_kernels
for kv in $KVER_LIST; do
    build_image "$kv" || RC=1
    build_boot "$kv" || RC=1
done

if [ "$BOOTLOADER" = grub ] && [ -e /etc/grub.d/40_custom ]; then
    newest=$(ls -1 /usr/lib/modules 2>/dev/null | sort -V | tail -1)
    if [ -n "$newest" ]; then
        _img=boot/$(booster_img "$newest" | sed 's|^/||')
        sed_inplace /etc/grub.d/40_custom -e "s|^    linux /boot/vmlinuz-.*|    linux /boot/vmlinuz-$newest $CMDLINE|" -e "s|^    initrd /boot/[^ ]*|    initrd /$_img|"
        command -v update-grub >/dev/null 2>&1 && update-grub >/dev/null 2>&1
        echo "chimera-kernel-refresh: grub.cfg refreshed"
    fi
fi
exit $RC
KREOF
    _kf="$TARGET/usr/local/sbin/chimera-kernel-refresh"
    sed_inplace "$_kf" -e "s|@BOOTLOADER@|$BOOTLOADER|" \
           -e "s|@INITRAMFS_TYPE@|$INITRAMFS|" \
           -e "s|@UCODE@|$UCODE_IMG|" \
           -e "s|@FALLBACK@|$BOOT_FALLBACK|" \
           -e "s|@SECUREBOOT@|$SECUREBOOT|" -e "s|@CMDLINE@|$(kernel_cmdline)|"
    # The substitutions are the one place where a corrupted value produces a
    # system that boots the *wrong* initramfs silently: a truncated
    # INITRAMFS_TYPE="booste" made the hook fall through to the initramfs-tools
    # branch and phase 2 reported success while the UKI still held the old
    # initrd. Verify what was written.
    for _pair in "BOOTLOADER=$BOOTLOADER" "INITRAMFS_TYPE=$INITRAMFS" \
                 "FALLBACK=$BOOT_FALLBACK" "SECUREBOOT=$SECUREBOOT"; do
        _name=${_pair%%=*}
        _want=${_pair#*=}
        grep -q "^${_name}=\"${_want}\"\$" "$_kf" ||
            die "generated $_kf has $_name != '$_want' (substitution went wrong)"
    done
    chmod 755 "$_kf"

    # the hook Chimera actually calls when the module tree changes
    mkdir -p "$TARGET/etc/kernel.d"
    cat >"$TARGET/etc/kernel.d/60-uki" <<'KREOF'
#!/bin/sh
# runs from Chimera's base-kernel trigger whenever a kernel module changes
exec /usr/local/sbin/chimera-kernel-refresh --force "$@"
KREOF
    chmod 755 "$TARGET/etc/kernel.d/60-uki"
    info "kernel.d hook installed: /etc/kernel.d/60-uki"

    # the cmdline is baked into chimera-kernel-refresh, and that script prefers
    # this file when it exists -- so the mode and any parameter are editable with
    # an editor plus 'chimera-kernel-refresh --force'
    # kernel_cmdline, not the @CMDLINE@ placeholder: that one is replaced by sed
    # inside the generated script only, and writing it literally here would make
    # the script prefer a file whose content is "@CMDLINE@" -- a broken boot
    mkdir -p "$TARGET/etc/kernel"
    printf '%s\n' "$(kernel_cmdline)" >"$TARGET/etc/kernel/cmdline" || \
        die "could not write /etc/kernel/cmdline"
    info "kernel cmdline: /etc/kernel/cmdline ($(kernel_cmdline))"
}

install_bootloader() {
    case $BOOTLOADER in
        grub) install_grub ;;
        systemd-boot) install_systemd_boot ;;
        uki) install_uki ;;
        efistub) install_efistub ;;
    esac
}

# ---------------------------------------------------------------------------
# optional: charaWC wayland stack
# ---------------------------------------------------------------------------
# The stack comes as .apk packages built in CI. Nothing is
# compiled here, so it works when sr.ht is unreachable and takes seconds.
# luciole is published only by this overlay and may not be there yet. A missing
# file manager is not a reason to abort an install that is otherwise fine.
# apk appends /<arch> to a repository URL, so a base that already ends in
# /x86_64 would be asked for /x86_64/x86_64/APKINDEX.tar.gz. Strip it when the
# URL is used as a repository; keep PREBUILT_REPO intact for the GitHub API
# fallback, which needs the arch directory in the listing path.
prebuilt_base() {
    printf '%s' "$PREBUILT_REPO" | sed -e 's|/x86_64$||' -e 's|/aarch64$||'
}

install_luciole_prebuilt() {
    [ "$FILEMANAGER" = luciole ] || return 0
    _lbase=$(prebuilt_base)
    # _trust and _base were globals left behind by the caller; calling this
    # function from anywhere else aborted under set -u or lied about the URL
    prebuilt_install_key
    _ltrust="$_PB_TRUST"
    if tchroot "apk add $_ltrust --repository '$_lbase' luciole" 2>/dev/null; then
        info "luciole installed from $_lbase"
    else
        warn "luciole is not in $_lbase: the repository is missing it (CI publishes every template in cports/extra)"
        return 0
    fi

    # xdg-desktop-portal picks its FileChooser backend from portals.conf, and
    # nothing prefers luciole by default: the package ships ls portal file, but
    # gtk would answer the dialog even though luciole is the file manager that is
    # actually running. Without this file the portal keeps working -- it just
    # opens the wrong dialog, which is why nobody notices it is missing.
    _lh=""
    [ -n "$USER_NAME" ] && _lh=$(tchroot_out "eval echo ~$USER_NAME" | tr -d '\r')
    [ -n "$_lh" ] || return 0
    mkdir -p "$TARGET$_lh/.config/xdg-desktop-portal"
    # default=gtk is what answers every portal except the file chooser, and the
    # ';gtk' suffix is the fallback when luciole is not running: without it the
    # dialog simply does not appear
    cat >"$TARGET$_lh/.config/xdg-desktop-portal/portals.conf" <<'EOP'
[preferred]
default=gtk
org.freedesktop.impl.portal.FileChooser=luciole;gtk
EOP
    chmod 644 "$TARGET$_lh/.config/xdg-desktop-portal/portals.conf"
    tchroot "chown -R '$USER_NAME' '$_lh/.config/xdg-desktop-portal'" 2>/dev/null || true
    info "portals.conf written: the file chooser is luciole's"
}

# Install from the prebuilt overlay, tolerating names it does not have yet.
# apk refuses the whole transaction when one name is unknown, and the overlay
# can lag behind this script (a package added here, published by the next CI
# run), which used to abort an install that was otherwise fine.
#
# The repository public key is fetched and pinned BEFORE the disk is touched
# (prebuilt_check_key runs from main() before wipe_disk): its sha256 must match
# PREBUILT_KEY_SHA256, otherwise the install aborts with the disk intact. There
# is no untrusted path: with a verified key every apk call is checked against
# it, and a failure is a failure instead of silently retrying without the key.
#
# prebuilt_check_key runs once; prebuilt_install_key copies the already verified
# file into the target. Both are idempotent, so booster, luciole and the stack
# can call prebuilt_install_key in any order.
_PB_KEY_DONE=no
_PB_KEY_FILE=""
_PB_KEY_NAME=""
_PB_KEY_INSTALLED=no
_PB_TRUST=""
_PB_REPO_SAVED=""
prebuilt_check_key() {
    [ "$_PB_KEY_DONE" = yes ] && return 0
    case $PREBUILT_KEY_SHA256 in
        ''|*[!0-9a-f]*)
            die "PREBUILT_KEY_SHA256 must be a lowercase sha256 hex digest (got '$PREBUILT_KEY_SHA256')" ;;
    esac
    [ "${#PREBUILT_KEY_SHA256}" -eq 64 ] ||
        die "PREBUILT_KEY_SHA256 must be a sha256 hex digest (64 chars, got ${#PREBUILT_KEY_SHA256})"
    _pkbase=${PREBUILT_REPO%/}
    # the repository lives at <site>/apk/<category>/<arch> and the keys at
    # <site>/apk/keys, so drop the last two path components
    _apkroot=$(printf '%s' "$_pkbase" | sed 's#/[^/]*/[^/]*$##')
    _keys="$_apkroot/keys"
    _kname=""
    _kurl=""
    if [ -n "$PREBUILT_KEY" ]; then
        _kname=${PREBUILT_KEY##*/}
        _kurl=$PREBUILT_KEY
    else
        # curl comes with the live image's package set; fetch (chimerautils)
        # covers the case where only the base tools are there. Keep the real
        # curl/fetch error: on real hardware this failed before the key check
        # and the old message named neither network/DNS nor the clock.
        _kerr=""
        _errf=$(mktemp) || _errf=""
        if have curl; then
            _kout=$(curl -fsSL --max-time 20 "$_keys/NAME" 2>"${_errf:-/dev/null}")
            _krc=$?
            if [ "$_krc" -ne 0 ]; then
                _kerr="curl exit $_krc"
                [ -n "$_errf" ] && [ -s "$_errf" ] &&
                    _kerr="$_kerr: $(tr '\n' ' ' <"$_errf")"
            fi
            _kname=$(printf '%s' "$_kout" | tr -d '\r' | head -1)
        fi
        if [ -z "$_kname" ] && have fetch; then
            _kout=$(fetch -qo - "$_keys/NAME" 2>"${_errf:-/dev/null}")
            _krc=$?
            if [ "$_krc" -ne 0 ]; then
                _kerr="${_kerr:+$_kerr; }fetch exit $_krc"
                [ -n "$_errf" ] && [ -s "$_errf" ] &&
                    _kerr="$_kerr: $(tr '\n' ' ' <"$_errf")"
            fi
            _kname=$(printf '%s' "$_kout" | tr -d '\r' | head -1)
        fi
        [ -n "$_errf" ] && rm -f "$_errf"
        if [ -z "$_kname" ]; then
            die "could not read the repository key name from $_keys/NAME (${_kerr:-no curl/fetch response}); check network/DNS and the clock (date -u), or set PREBUILT_KEY"
        fi
        _kurl="$_keys/$_kname"
    fi
    # the name becomes a path inside /usr/lib/apk/keys: never let it escape
    case $_kname in
        ''|*/*|.*) die "invalid repository key name: '$_kname'" ;;
    esac
    _kfile=$(mktemp) || die "mktemp failed"
    _kerr=""
    _errf=$(mktemp) || _errf=""
    if have curl; then
        if ! curl -fsSL --max-time 30 -o "$_kfile" "$_kurl" 2>"${_errf:-/dev/null}"; then
            _kerr="curl: $([ -n "$_errf" ] && tr '\n' ' ' <"$_errf")"
        fi
    fi
    if [ ! -s "$_kfile" ] && have fetch; then
        if ! fetch -qo "$_kfile" "$_kurl" 2>"${_errf:-/dev/null}"; then
            _kerr="${_kerr:+$_kerr; }fetch: $([ -n "$_errf" ] && tr '\n' ' ' <"$_errf")"
        fi
    fi
    [ -n "$_errf" ] && rm -f "$_errf"
    if [ ! -s "$_kfile" ]; then
        rm -f "$_kfile"
        die "could not fetch the repository key from $_kurl (${_kerr:-empty response}); check network/DNS and the clock (date -u), or set PREBUILT_KEY; refusing to continue without a verified key"
    fi
    _kgot=$(openssl dgst -sha256 "$_kfile" 2>/dev/null | awk '{print $NF}')
    [ -n "$_kgot" ] || _kgot=$(sha256sum "$_kfile" 2>/dev/null | awk '{print $1}')
    if [ "$_kgot" != "$PREBUILT_KEY_SHA256" ]; then
        rm -f "$_kfile"
        die "repository key $_kurl has sha256 $_kgot, expected $PREBUILT_KEY_SHA256; refusing to touch the disk"
    fi
    _PB_KEY_FILE=$_kfile
    _PB_KEY_NAME=$_kname
    _PB_KEY_DONE=yes
    _PB_TRUST=""
    info "repository key verified: $_kname (sha256 $PREBUILT_KEY_SHA256)"
    return 0
}

prebuilt_install_key() {
    if [ "$_PB_KEY_DONE" != yes ] || [ -z "${_PB_KEY_FILE:-}" ] || [ ! -s "$_PB_KEY_FILE" ]; then
        # the check in main() runs before the disk is wiped; this covers any
        # other caller and still refuses a mismatch
        prebuilt_check_key
    fi
    if [ "$_PB_KEY_INSTALLED" = yes ]; then
        _PB_TRUST=""
        return 0
    fi
    # apk matches the signature against a key file named exactly as the index
    # says, and Chimera keeps keys in /usr/lib/apk/keys, not /etc
    tchroot "mkdir -p /usr/lib/apk/keys" || die "could not create /usr/lib/apk/keys in the target"
    cp "$_PB_KEY_FILE" "$TARGET/usr/lib/apk/keys/$_PB_KEY_NAME" ||
        die "could not copy the repository key into the target"
    chmod 644 "$TARGET/usr/lib/apk/keys/$_PB_KEY_NAME"
    _kgot=$(openssl dgst -sha256 "$TARGET/usr/lib/apk/keys/$_PB_KEY_NAME" 2>/dev/null | awk '{print $NF}')
    [ -n "$_kgot" ] || _kgot=$(sha256sum "$TARGET/usr/lib/apk/keys/$_PB_KEY_NAME" 2>/dev/null | awk '{print $1}')
    if [ "$_kgot" != "$PREBUILT_KEY_SHA256" ]; then
        rm -f "$TARGET/usr/lib/apk/keys/$_PB_KEY_NAME"
        die "installed repository key does not match the pinned sha256 ($_kgot != $PREBUILT_KEY_SHA256)"
    fi
    _PB_TRUST=""
    _PB_KEY_INSTALLED=yes
    rm -f "$_PB_KEY_FILE"
    _PB_KEY_FILE=""
    info "repository key installed: /usr/lib/apk/keys/$_PB_KEY_NAME"
    return 0
}

prebuilt_add() {
    _pal="$1"; _prepo=$2; _ptrust=$3
    _round=0
    while [ "$_round" -lt 4 ]; do
        _round=$((_round + 1))
        # streamed, so a refusal from apk is visible instead of only in the log
        if tchroot_stream "apk add --repository '$_prepo' $_ptrust $_pal"; then
            # apk only learns the repository from --repository for this one
            # command: without persisting it, every later 'apk add' warns that
            # these packages are "no longer available from a repository" and
            # 'apk upgrade' can never update the stack
            if [ -z "$_PB_REPO_SAVED" ]; then
                tchroot "mkdir -p /etc/apk/repositories.d &&
                    printf '%s\\n' '$_prepo' > /etc/apk/repositories.d/03-chimera-install.list" &&
                    info "repository saved: /etc/apk/repositories.d/03-chimera-install.list ($_prepo)"
                _PB_REPO_SAVED=yes
            fi
            return 0
        fi
        _pmiss=$(tail -80 "$LOG" 2>/dev/null |
                 sed -n 's/^  \([^ ]*\) (no such package).*/\1/p' |
                 sort -u | tr '\n' ' ')
        [ -n "$_pmiss" ] || return 1
        for _pm in $_pmiss; do
            case $_pm in
                neuwld|neuswc|charawc)
                    die "the prebuilt repository does not carry $_pm; point PREBUILT_REPO at a repository that has the stack" ;;
            esac
            warn "not in the prebuilt repository yet (skipping): $_pm"
            _pal=$(printf '%s\n' $_pal | grep -vx "$_pm" | tr '\n' ' ')
        done
    done
    return 1
}

install_wayland_stack_prebuilt() {
    # DESKTOP=no means a system with no desktop at all: without this guard the
    # "minimal" answers file still pulled charawc/neuswc/neuwld plus rofi, grim,
    # slurp, swaylock and wl-clipboard, and could even die after the disk was
    # already wiped when the overlay was unreachable
    [ "$DESKTOP" = yes ] || return 0
    msg "Installing the charaWC stack from prebuilt packages"
    # _base keeps the arch directory: the index URL, the GitHub API listing and
    # the direct .apk URLs all live under it. _repo drops it because apk appends
    # /<arch> itself when the URL is used as a repository.
    _base=$PREBUILT_REPO
    _repo=$(prebuilt_base)
    # one neuwld for every GPU: its gbm backend goes through Mesa/EGL, so AMD,
    # Intel and NVIDIA all accelerate with the same single package -- there is
    # no second build and nothing to ask the user about
    # wallust derives the palette from the wallpaper: it feeds foot, rofi,
    # mako, luciole, charabar and swaylock (see setup_wallust)
    _pk="neuwld neuswc charawc wallust"
    [ "$FILEMANAGER" = luciole ] && _pk="$_pk luciole"
    # the notifier is not in this overlay: mako ships in Chimera's main
    # repository, so install_extras adds it with plain apk
    [ "$ROFI" = yes ] && _pk="$_pk rofi"
    [ "$SCREENSHOT" = grim ] && _pk="$_pk grim slurp wl-clipboard"
    [ "$LOCKER" = swaylock ] && _pk="$_pk swaylock"
    [ "$ROFI_EMOJI" = yes ] && _pk="$_pk wl-clipboard"

    # the key was fetched and pinned by prebuilt_check_key before the disk was
    # wiped; prebuilt_install_key copies that verified file into the target and
    # leaves _PB_TRUST empty. There is no untrusted retry: if apk refuses the
    # signature the install stops instead of installing unsigned packages.
    prebuilt_install_key
    _trust="$_PB_TRUST"

    # Try the repository first and let apk answer. The old version downloaded
    # the index, sniffed it with tar/adbdump and grepped for .SIGN before

    # trusting apk to do the same -- and when any of that sniffing failed it
    # took the .apk-listing fallback, which needs a gh-pages branch that an
    # Actions-deployed Pages site does not have.
    if prebuilt_add "$_pk" "$_repo" "$_trust"; then
        info "installed from the signed repository $_base: $_pk"
        install_luciole_prebuilt
        finish_wayland_stack
        return 0
    fi
    warn "apk could not install from $_repo; trying the .apk file listing"
    warn "$_base has no usable APKINDEX.tar.gz; listing the .apk files instead"

    # 2. fallback for a plain file listing on a GitHub Pages host: derive the API
    # URL from the Pages URL so one variable controls both.
    _api=""
    case $_base in
        *github.io/*)
            _ghrepo=$(printf '%s' "$_base" |
                sed -n 's|https://\([^.]*\)\.github\.io/\([^/]*\)/.*|\1/\2|p')
            _dir=$(printf '%s' "$_base" |
                sed -n 's|https://[^/]*/[^/]*/\(.*\)|\1|p')
            [ -n "$_ghrepo" ] &&
                # the ref is only a hint: an Actions-deployed Pages site has no
                # gh-pages branch, and the files live in the artifact, not the repo
                _api="https://api.github.com/repos/$_ghrepo/contents/$_dir?ref=gh-pages"
            ;;
    esac
    [ -n "$_api" ] ||
        die "no usable APKINDEX.tar.gz at $_base and the host is not GitHub Pages (set PREBUILT_REPO)"
    # The APKINDEX published on gh-pages is not a gzip stream (it starts with
    # "ADBd"), so `apk update` cannot parse that repository and installing by
    # name fails. List the directory through the GitHub API instead and install
    # the .apk files by URL -- their runtime dependencies still come from main.
    # tchroot logs its output instead of returning it, so fetch the listing with
    # the live environment's fetch (the ISO has fetch, not curl)
    _idx=""
    mkdir -p "$TARGET/tmp"
    if have fetch; then
        fetch -q -o "$TARGET/tmp/prebuilt.json" "$_api" 2>/dev/null || true
        [ -f "$TARGET/tmp/prebuilt.json" ] && _idx=$(cat "$TARGET/tmp/prebuilt.json")
    fi
    if [ -z "$_idx" ]; then
        tchroot "curl -fsSL -o /tmp/prebuilt.json '$_api'" || warn "could not list the prebuilt repository"
        [ -f "$TARGET/tmp/prebuilt.json" ] && _idx=$(cat "$TARGET/tmp/prebuilt.json")
    fi
    _urls=""
    # GitHub answers with compact, single-line JSON when it is not asked for
    # pretty printing, so split on commas and tolerate any spacing after "name":
    _names=$(tr ',' '\n' <"$TARGET/tmp/prebuilt.json" 2>/dev/null)
    for _p in $_pk; do
        _v=$(printf '%s\n' "$_names" |
            sed -n "s/.*\"name\": *\"$_p-\([0-9][^\"]*\)\.apk\".*/\1/p" |
            sort -rV | head -1)
        if [ -n "$_v" ]; then
            _urls="$_urls $_base/$_p-$_v.apk"
        else
            warn "prebuilt package not found: $_p"
        fi
    done
    [ -n "$_urls" ] || die "could not resolve any prebuilt package from $_api"
    info "downloading:$_urls"
    tchroot "mkdir -p /tmp/pre && cd /tmp/pre && for u in $_urls; do curl -fsSLO \"\$u\" || exit 1; done" ||
        die "could not download the prebuilt packages"
    tchroot "apk add $_trust /tmp/pre/*.apk" ||
        die "could not install the prebuilt stack"
    tchroot "rm -rf /tmp/pre"
    info "installed: $_pk"
    install_luciole_prebuilt
    finish_wayland_stack
}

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

write_mpv_config() {
    # <home inside target>: write ~/.config/mpv/mpv.conf for MPV=yes
    _mpv_h=$1
    [ -n "$_mpv_h" ] || return 1
    mkdir -p "$TARGET$_mpv_h/.config/mpv" || return 1
    cat >"$TARGET$_mpv_h/.config/mpv/mpv.conf" <<'MPVCONF'
# written by chimera-install: GPU rendering + VA-API hardware decoding
vo=gpu
hwdec=vaapi
MPVCONF
    chmod 644 "$TARGET$_mpv_h/.config/mpv/mpv.conf" || return 1
    if [ -n "${USER_NAME:-}" ]; then
        tchroot "chown -R '$USER_NAME' '$_mpv_h/.config/mpv'" 2>/dev/null || true
    fi
    return 0
}

extra_file() {
    # <path relative to extras/> <absolute destination inside the target>
    # The tree ships with the repository (extras/), so a local copy is used
    # first. The URL fallback is for a standalone curl-piped installer, and it
    # used to be the only path -- pointing at a repository that does not exist,
    # silently: curl failed, the && short-circuited, and powermenu was simply
    # missing from the installed system.
    _rel=$1
    _dst=$2
    _local=$(dirname "$0")/extras/$_rel
    if [ -f "$_local" ]; then
        mkdir -p "$(dirname "$TARGET$_dst")"
        cp "$_local" "$TARGET$_dst" && chmod 755 "$TARGET$_dst" || return 1
        info "extras: $_rel (local)"
        return 0
    fi
    mkdir -p "$(dirname "$TARGET$_dst")"
    if have curl && curl -fsSL --max-time 20 -o "$TARGET$_dst" "$EXTRAS_URL/$_rel" 2>/dev/null; then
        chmod 755 "$TARGET$_dst"
        info "extras: $_rel (downloaded)"
        return 0
    fi
    # The live ISO has fetch (chimerautils), not curl. A standalone
    # `curl ... | sh` installer has no local extras/ either, so without this
    # branch powermenu and cliphist-menu were silently missing.
    if have fetch && fetch -q -o "$TARGET$_dst" "$EXTRAS_URL/$_rel" 2>/dev/null; then
        chmod 755 "$TARGET$_dst"
        info "extras: $_rel (fetched)"
        return 0
    fi
    warn "could not install extras/$_rel: no local copy and $EXTRAS_URL is unreachable"
    return 1
}


# wallpaper: fetched at install time so the target does not need a browser
install_wallpaper() {
    [ "$WALLPAPER" != no ] || return 0
    [ "$DESKTOP" = yes ] || return 0
    [ -n "$WALLPAPER_URL" ] || return 0
    msg "Installing the wallpaper"
    mkdir -p "$TARGET/usr/share/backgrounds"
    # One source is not enough: upload.wikimedia.org refuses requests from
    # some networks, and the two-phase test came out with a black desktop
    # because of it. Try the dotfiles photo afterwards.
    _wgot=no
    # the live image has fetch, not curl, and upload.wikimedia.org answers 403
    # to a client that does not look like a browser
    for _wu in "$WALLPAPER_URL" "$WALLPAPER_URL_2"; do
        [ -n "$_wu" ] || continue
        rm -f "$TARGET$WALLPAPER_FILE"
        if have curl && curl -fsSL -A 'Mozilla/5.0 (X11; Linux x86_64)' \
                --max-time 120 -o "$TARGET$WALLPAPER_FILE" "$_wu" 2>/dev/null; then
            :
        # Chimera's fetch has no -H: it takes --user-agent=, and the -H form
        # fails with "parse error" (which is how the wallpaper never arrived and
        # the desktop booted black)
        elif have fetch && fetch -q -o "$TARGET$WALLPAPER_FILE" \
                --user-agent='Mozilla/5.0 (X11; Linux x86_64)' "$_wu" 2>/dev/null; then
            :
        else
            rm -f "$TARGET$WALLPAPER_FILE"
            continue
        fi
        # charawc decodes the wallpaper with libspng: a JPEG saved under a .png
        # name is refused and the desktop stays black with no error, so the
        # magic is checked here and the next source gets a turn
        if [ "$(od -An -tx1 -N8 "$TARGET$WALLPAPER_FILE" 2>/dev/null | tr -d ' \n')" = 89504e470d0a1a0a ]; then
            _wgot=yes
            break
        fi
        warn "$_wu is not a PNG and charawc only reads PNG; trying the next source"
        rm -f "$TARGET$WALLPAPER_FILE"
    done
    if [ "$_wgot" = yes ]; then
        chmod 644 "$TARGET$WALLPAPER_FILE"
        info "wallpaper: $WALLPAPER_FILE ($(du -h "$TARGET$WALLPAPER_FILE" | cut -f1))"
    else
        rm -f "$TARGET$WALLPAPER_FILE"
        warn "could not download the wallpaper from any source; the desktop stays black until you set one"
    fi
}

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
# wallust turns the wallpaper into a palette and writes it into two places:
#
#   ~/.config/foot/colors.ini        -- included from foot.ini, so the [colors]
#                                       block is the only thing that changes and
#                                       the rest of the terminal config survives
#   ~/.config/luciole/colors.toml    -- luciole's palette file. It is not
#                                       settings.toml (the overrides file): this
#                                       one holds the Material colour roles and
#                                       luciole *watches* it, applying a new
#                                       palette without a restart
#
# The templates live in ~/.config/wallust/templates so they can be edited;
# wallust.toml only maps template -> target. The template names are relative to
# this config's templates/ directory: a "~" there is taken literally and the run
# fails with "No such file or directory".
setup_wallust() {
    [ "$DESKTOP" = yes ] || return 0
    msg "Configuring wallust (palette from the wallpaper)"
    _wc="$_h/.config/wallust"
    mkdir -p "$TARGET$_wc/templates" "$TARGET$_h/.config/foot" \
        "$TARGET$_h/.config/luciole" "$TARGET$_h/.config/rofi" "$TARGET$_h/.config/mako" \
        "$TARGET$_h/.config/charawc" "$TARGET$_h/.config/swaylock"

    # only the targets that exist on this install: a template whose program is
    # not installed would just create a stray config directory
    cat >"$TARGET$_wc/wallust.toml" <<'EOW'
# written by chimera-install
# `wallust run <image>` regenerates every target below; the installer runs it
# once, later runs are manual. rofi/swaylock backgrounds are chosen from
# charawc config.lua by their wrappers, not by these templates.
[templates]
foot = { template = "foot.ini", target = "~/.config/foot/colors.ini" }
charabar = { template = "charawc.env", target = "~/.config/charawc/wallust.env" }
EOW
    [ "$FILEMANAGER" = luciole ] &&
        printf 'luciole = { template = "luciole.toml", target = "~/.config/luciole/colors.toml" }\n' \
            >>"$TARGET$_wc/wallust.toml"
    [ "$ROFI" = yes ] &&
        printf 'rofi = { template = "rofi.rasi", target = "~/.config/rofi/colors.rasi" }\n' \
            >>"$TARGET$_wc/wallust.toml"
    [ "$NOTIFIER" = mako ] &&
        printf 'mako = { template = "mako.conf", target = "~/.config/mako/colors" }\n' \
            >>"$TARGET$_wc/wallust.toml"
    [ "$LOCKER" = swaylock ] &&
        printf 'swaylock = { template = "swaylock.conf", target = "~/.config/swaylock/config" }\n' \
            >>"$TARGET$_wc/wallust.toml"

    cat >"$TARGET$_wc/templates/foot.ini" <<'EOW'
# written by chimera-install: foot colours, regenerated by wallust.
# foot 1.28 uses [colors-dark]/[colors-light] and rejects the old [colors], and
# the cursor colours live here as cursor=<text> <cursor>. foot wants RRGGBB, so
# the leading '#' that wallust prints is stripped.
[colors-dark]
alpha=1.0
background={{ background | strip }}
foreground={{ foreground | strip }}
cursor={{ background | strip }} {{ foreground | strip }}
regular0={{ color0 | strip }}
regular1={{ color1 | strip }}
regular2={{ color2 | strip }}
regular3={{ color3 | strip }}
regular4={{ color4 | strip }}
regular5={{ color5 | strip }}
regular6={{ color6 | strip }}
regular7={{ color7 | strip }}
bright0={{ color8 | strip }}
bright1={{ color9 | strip }}
bright2={{ color10 | strip }}
bright3={{ color11 | strip }}
bright4={{ color12 | strip }}
bright5={{ color13 | strip }}
bright6={{ color14 | strip }}
bright7={{ color15 | strip }}

# the desktop has one palette; repeating it keeps foot from falling back to its
# built-in light colours when a client asks for a light scheme
[colors-light]
alpha=1.0
background={{ background | strip }}
foreground={{ foreground | strip }}
cursor={{ background | strip }} {{ foreground | strip }}
regular0={{ color0 | strip }}
regular1={{ color1 | strip }}
regular2={{ color2 | strip }}
regular3={{ color3 | strip }}
regular4={{ color4 | strip }}
regular5={{ color5 | strip }}
regular6={{ color6 | strip }}
regular7={{ color7 | strip }}
bright0={{ color8 | strip }}
bright1={{ color9 | strip }}
bright2={{ color10 | strip }}
bright3={{ color11 | strip }}
bright4={{ color12 | strip }}
bright5={{ color13 | strip }}
bright6={{ color14 | strip }}
bright7={{ color15 | strip }}
EOW

    # the 28 roles luciole knows (lib/ui/palette.h), in snake_case, mapped from
    # wallust's 16-colour palette. Unknown keys are ignored by luciole, so this
    # stays valid if upstream adds or drops a role.
    cat >"$TARGET$_wc/templates/luciole.toml" <<'EOW'
# written by chimera-install: luciole palette, regenerated by wallust.
# luciole watches this file and swaps the palette live -- do not confuse it with
# settings.toml, which holds the user's overrides.
# Every value must be a quoted hex string: luciole rejects a bare #rrggbb.
[colors]
# Accents stay coloured; containers are dark tints, never bright wallust
# greys: luciole draws menu/popover backgrounds with surface_container_high
# and their labels with on_surface, so both must stay on the dark side of the
# palette (colour8 almost made the three-dot menu unreadable).
primary = "{{ color3 | saturate(0.2) }}"
on_primary = "{{ background }}"
primary_container = "{{ color3 | darken(0.5) }}"
on_primary_container = "{{ foreground }}"
secondary = "{{ color1 | lighten(0.1) }}"
on_secondary = "{{ background }}"
secondary_container = "{{ color1 | darken(0.5) }}"
on_secondary_container = "{{ foreground }}"
tertiary = "{{ color5 }}"
on_tertiary = "{{ background }}"
tertiary_container = "{{ color5 | darken(0.5) }}"
on_tertiary_container = "{{ foreground }}"
error = "{{ color5 | saturate(0.45) | lighten(0.12) }}"
on_error = "{{ background }}"
error_container = "{{ color5 | saturate(0.45) | darken(0.45) }}"
on_error_container = "{{ foreground }}"
surface = "{{ background }}"
on_surface = "{{ foreground }}"
on_surface_variant = "{{ foreground | darken(0.2) }}"
surface_container_low = "{{ background | lighten(0.06) }}"
surface_container = "{{ background | lighten(0.10) }}"
surface_container_high = "{{ color0 }}"
surface_container_highest = "{{ color0 | lighten(0.08) }}"
outline_variant = "{{ color0 | lighten(0.18) }}"
shadow = "#000000"
scrim = "#000000"
hover = "{{ color3 | darken(0.45) }}"
on_hover = "{{ foreground }}"
EOW

    # rofi reads its palette from colors.rasi (theme.rasi does `@import
    # "colors"` and `@import "wallpaper"`; the ~/.local/bin/rofi wrapper writes
    # wallpaper.rasi from charaWC's config.lua each launch).
    cat >"$TARGET$_wc/templates/rofi.rasi" <<'EOW'
/* written by chimera-install: rofi palette, regenerated by wallust */
* {
    font:                        "SpaceMono Nerd Font 10";
    background:                  {{ background }};
    background-alt:              {{ color0 }};
    foreground:                  {{ foreground }};
    selected:                    {{ color5 }};
    active:                      {{ color3 }};
    urgent:                      {{ color1 }};
}
EOW

    # mako has no template system of its own, but it does have include=, so the
    # colours live in their own file and the rest of the config stays put
    cat >"$TARGET$_wc/templates/mako.conf" <<'EOW'
# written by chimera-install: mako colours, regenerated by wallust
background-color={{ background }}ee
text-color={{ foreground }}
border-color={{ color3 }}
border-size=1
border-radius=5

[urgency=critical]
border-color={{ color1 }}
EOW

    # charabar/charawc colours reach config.lua through the environment, since
    # charaWC's config parser has no include/dofile: start-charawc.sh sources
    # this after wallust and before swc-launch charawc.
    cat >"$TARGET$_wc/templates/charawc.env" <<'EOW'
# written by chimera-install; regenerated by wallust; sourced by start-charawc.sh
export WALLUST_BAR_BACKGROUND="{{ background }}"
export WALLUST_BAR_FOREGROUND="{{ foreground }}"
export WALLUST_BAR_ACCENT="{{ color3 }}"
export WALLUST_BAR_MUTED="{{ color8 }}"
export WALLUST_RING_FOCUSED="{{ foreground }}"
export WALLUST_RING_UNFOCUSED="{{ foreground | darken(0.4) }}"
EOW

    # swaylock has no blur or clock; the thin-ring style keeps the wallpaper
    # visible inside the ring and keeps the current XKB layout on screen.
    {
        printf '# written by chimera-install; regenerated by wallust\n'
        cat <<'EOW'
scaling=fill
color={{ background }}
inside-color={{ background }}00
ring-color={{ color3 | saturate(0.2) }}
ring-ver-color={{ foreground }}
ring-wrong-color={{ color5 | saturate(0.45) | lighten(0.12) }}
ring-clear-color={{ foreground }}
line-color={{ background }}00
line-ver-color={{ background }}00
line-wrong-color={{ background }}00
line-clear-color={{ background }}00
separator-color={{ background }}00
text-color={{ foreground }}
text-ver-color={{ foreground }}
text-wrong-color={{ color5 | saturate(0.45) | lighten(0.12) }}
text-clear-color={{ foreground }}
key-hl-color={{ foreground }}
bs-hl-color={{ color5 | saturate(0.45) | lighten(0.12) }}
caps-lock-key-hl-color={{ color5 | saturate(0.45) | lighten(0.12) }}
caps-lock-bs-hl-color={{ color5 | saturate(0.45) | lighten(0.12) }}
font=SpaceMono Nerd Font
font-size=24
indicator-radius=72
indicator-thickness=3
indicator-idle-visible
show-failed-attempts
show-keyboard-layout
layout-bg-color={{ background }}CC
layout-border-color={{ color0 | lighten(0.18) }}
layout-text-color={{ foreground }}
EOW
    } >"$TARGET$_wc/templates/swaylock.conf"

    # foot: the include pulls the generated colours in; the rest is static. The
    # absolute path is expanded here because foot does not expand ~ in include=
    cat >"$TARGET$_h/.config/foot/foot.ini" <<EOF
# written by chimera-install
include=$_h/.config/foot/colors.ini

[main]
font=SpaceMono Nerd Font:size=10
pad=8x8
dpi-aware=no

[cursor]
style=beam
EOF

    # a first colours.ini so foot has something to include before the palette is
    # generated (wallust overwrites it on the first login)
    cat >"$TARGET$_h/.config/foot/colors.ini" <<'EOF'
[colors-dark]
background=282828
foreground=d4be98
cursor=282828 d4be98
regular0=282828
regular1=ea6962
regular2=a9b665
regular3=d8a657
regular4=7daea3
regular5=d3869b
regular6=89b482
regular7=d4be98
bright0=3c3836
bright1=ea6962
bright2=a9b665
bright3=d8a657
bright4=7daea3
bright5=d3869b
bright6=89b482
bright7=ddc7a1

[colors-light]
background=282828
foreground=d4be98
cursor=282828 d4be98
regular0=282828
regular1=ea6962
regular2=a9b665
regular3=d8a657
regular4=7daea3
regular5=d3869b
regular6=89b482
regular7=d4be98
bright0=3c3836
bright1=ea6962
bright2=a9b665
bright3=d8a657
bright4=7daea3
bright5=d3869b
bright6=89b482
bright7=ddc7a1
EOF

    # the same fallback for every other target: theme.rasi does @import
    # "colors" and mako does include=~/.config/mako/colors, so a missing file
    # is a parse error in rofi and mako, not just a grey theme. luciole ships
    # its own defaults, but writing the file keeps the four in step.
    if [ "$ROFI" = yes ]; then
        cat >"$TARGET$_h/.config/rofi/colors.rasi" <<'EOF'
/* fallback palette written by chimera-install; wallust replaces this file */
* {
    background:                  #282828;
    background-alt:              #3c3836;
    foreground:                  #d4be98;
    selected:                    #d3869b;
    active:                      #7daea3;
    urgent:                      #ea6962;
}
EOF
    fi
    if [ "$NOTIFIER" = mako ]; then
        cat >"$TARGET$_h/.config/mako/colors" <<'EOF'
# fallback colours written by chimera-install; wallust replaces this file
background-color=#282828ee
text-color=#d4be98
border-color=#7daea3
border-size=1
border-radius=5

[urgency=critical]
border-color=#ea6962
EOF
    fi
    if [ "$FILEMANAGER" = luciole ]; then
        cat >"$TARGET$_h/.config/luciole/colors.toml" <<'EOF'
# fallback palette written by chimera-install; wallust replaces this file.
# Every value must be a quoted hex string: luciole rejects a bare #rrggbb.
[colors]
primary = "#7daea3"
on_primary = "#282828"
primary_container = "#7daea3"
on_primary_container = "#d4be98"
secondary = "#a9b665"
on_secondary = "#282828"
secondary_container = "#a9b665"
on_secondary_container = "#d4be98"
tertiary = "#d3869b"
on_tertiary = "#282828"
tertiary_container = "#d3869b"
on_tertiary_container = "#d4be98"
error = "#ea6962"
on_error = "#282828"
error_container = "#ea6962"
on_error_container = "#282828"
surface = "#282828"
on_surface = "#d4be98"
on_surface_variant = "#d4be98"
surface_container_low = "#282828"
surface_container = "#282828"
surface_container_high = "#3c3836"
surface_container_highest = "#3c3836"
outline_variant = "#3c3836"
shadow = "#282828"
scrim = "#282828"
hover = "#3c3836"
on_hover = "#d4be98"
EOF
    fi

    # fallback env for charaWC/charabar and swaylock config before wallust runs
    cat >"$TARGET$_h/.config/charawc/wallust.env" <<'EOF'
# fallback palette written by chimera-install; wallust replaces this file
export WALLUST_BAR_BACKGROUND="#282828"
export WALLUST_BAR_FOREGROUND="#D4BE98"
export WALLUST_BAR_ACCENT="#D8A657"
export WALLUST_BAR_MUTED="#3C3836"
export WALLUST_RING_FOCUSED="#D4BE98"
export WALLUST_RING_UNFOCUSED="#7F725B"
EOF
    if [ "$LOCKER" = swaylock ]; then
        mkdir -p "$TARGET$_h/.local/bin"
        cat >"$TARGET$_h/.local/bin/swaylock" <<'SWAYWRAP'
#!/bin/sh
# Choose swaylock's background from charaWC's config.lua: its wallpaper path
# if the file exists, otherwise appearance.wallpaper.background if defined;
# with neither, swaylock keeps the wallust colour from its config file.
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
if [ -n "$_path" ] && [ -f "$_path" ]; then
    exec /usr/bin/swaylock -i "$_path" "$@"
fi
if [ -n "$_bg" ]; then
    exec /usr/bin/swaylock -c "$_bg" "$@"
fi
exec /usr/bin/swaylock "$@"
SWAYWRAP
        chmod 755 "$TARGET$_h/.local/bin/swaylock"
        {
            printf '# fallback written by chimera-install; wallust replaces this file\n'
            cat <<'EOF'
scaling=fill
color=#282828
inside-color=#28282800
ring-color=#7DAEA3
ring-ver-color=#D4BE98
ring-wrong-color=#EA6962
ring-clear-color=#D4BE98
line-color=#28282800
line-ver-color=#28282800
line-wrong-color=#28282800
line-clear-color=#28282800
separator-color=#28282800
text-color=#D4BE98
text-ver-color=#D4BE98
text-wrong-color=#EA6962
text-clear-color=#D4BE98
key-hl-color=#D4BE98
bs-hl-color=#EA6962
caps-lock-key-hl-color=#EA6962
caps-lock-bs-hl-color=#EA6962
font=SpaceMono Nerd Font
font-size=24
indicator-radius=72
indicator-thickness=3
indicator-idle-visible
show-failed-attempts
show-keyboard-layout
layout-bg-color=#282828CC
layout-border-color=#3C3836
layout-text-color=#D4BE98
EOF
        } >"$TARGET$_h/.config/swaylock/config"
    fi

    # generate now, so the first session already starts with the palette instead
    # of the fallbacks above; wallust only needs the image, no display
    if [ -n "$WALLPAPER_FILE" ] && [ -f "$TARGET$WALLPAPER_FILE" ] &&
        tchroot "command -v wallust >/dev/null 2>&1"; then
        if tchroot "HOME='$_h' XDG_CONFIG_HOME='$_h/.config' wallust run '$WALLPAPER_FILE'"; then
            info "palette generated from $WALLPAPER_FILE (foot, rofi, mako, luciole, charabar, swaylock)"
        else
            warn "wallust could not read $WALLPAPER_FILE; every target keeps the fallback colours above"
        fi
    fi

    # wallust ran as root in the chroot and writes into every selected target,
    # rofi and mako included: without the chown the next run as the user cannot
    # overwrite root-owned files
    # .cache itself was left root:root when wallust ran as root; starship and
    # Mesa then failed with Permission denied creating ~/.cache/{starship,mesa_shader_cache}
    mkdir -p "$TARGET$_h/.cache"
    tchroot "chown -R '$USER_NAME' '$_h/.config/wallust' '$_h/.config/foot' '$_h/.config/luciole' '$_h/.config/rofi' '$_h/.config/mako' '$_h/.config/charawc' '$_h/.config/swaylock' '$_h/.local/bin/swaylock' '$_h/.cache'" 2>/dev/null || true
    tchroot "chmod 644 '$_h/.config/foot/foot.ini' '$_h/.config/foot/colors.ini' '$_h/.config/luciole/colors.toml' '$_h/.config/rofi/colors.rasi' '$_h/.config/mako/colors' '$_h/.config/charawc/wallust.env' '$_h/.config/swaylock/config'" 2>/dev/null || true
    info "wallust config: $_wc (templates for foot, rofi, mako, luciole, charabar and swaylock)"
}

# ---------------------------------------------------------------------------
# finishing
# ---------------------------------------------------------------------------
finalize() {
    msg "Finalizing"
    umount_pseudo

    info "installed size: $(du -sh "$TARGET" 2>/dev/null | cut -f1)"

    [ -n "$SWAP_PART" ] && swapoff "$SWAP_PART" 2>/dev/null

    # unmount before closing the mapper: closing first is refused while the
    # filesystem is still mounted, and leaves $TARGET on a dead device
    umount -R "$TARGET" 2>/dev/null || warn "target is still mounted"
    [ "$FDE" = yes ] && cryptsetup close "$CRYPT_NAME" 2>/dev/null

    # EDK2 refuses (or silently ignores) a FAT volume with the dirty bit set,
    # and the ESP is written to until the very last moment; make sure it is
    # clean before the first boot
    if [ -n "$ESP_PART" ]; then
        sync
        fsck.fat -a "$ESP_PART" >>"$LOG" 2>&1 ||
            warn "fsck.fat on the ESP reported problems (see $LOG)"
    fi

    _clean_exit=1
    msg "Installation finished"
    cat <<EOF

  log:        $LOG
  boot:       $DISK ($FIRMWARE, $BOOTLOADER, initramfs: $INITRAMFS)
  hostname:   $HOSTNAME_T

  Remove the installation media and reboot. After the first boot:

    - log in as root (or $USER_NAME) and run 'iwctl' to join a wireless network
    - 'dinitctl list' shows the running services
    - for charawc, log in on a tty and run ~/start-charawc.sh

EOF
    if [ "$YES" != 1 ] && yesno "Reboot now?" no; then
        reboot
    fi
}

# ---------------------------------------------------------------------------
# main
# ---------------------------------------------------------------------------

# Leaving /dev/mapper open and $TARGET mounted after an interruption means the
# next run finds the disk busy, so always tear down unless we finished cleanly.
_clean_exit=0
# the file that carried the LUKS passphrase to cryptsetup (mode 600, in /run):
# deleted on the happy path, and again here, so a die between the two leaves no
# plaintext passphrase behind
_keyfile=""
# cleanup runs from EXIT only; the signal traps translate the signal into the
# conventional 128+sig exit status (INT 130, TERM and HUP 143) and that exit
# runs the EXIT trap once. Trapping cleanup on each signal made it run twice
# (once for the signal and again for the EXIT that followed) and left $? as
# whatever the interrupted command had returned.
install_traps() {
    trap cleanup EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    trap 'exit 143' HUP
}
cleanup() {
    _rc=$?
    [ "$_clean_exit" = 1 ] && return 0
    rm -f "${_keyfile:-}" "${_PB_KEY_FILE:-}" 2>/dev/null
    # booster's build moves <modules>/apk-dist aside; a die in between used to
    # leave it in /var/tmp and the installed system without the pristine tree
    for _bak in "$TARGET"/var/tmp/apk-dist.booster-bak; do
        [ -d "$_bak" ] || continue
        for _md in "$TARGET"/usr/lib/modules/*/; do
            [ -d "$_md" ] && [ ! -e "$_md/apk-dist" ] && mv "$_bak" "$_md/apk-dist" && \
                echo "chimera-install: restored apk-dist to $_md" >&2
        done
    done
    echo "" >&2
    echo "chimera-install: interrupted, cleaning up" >&2
    umount_pseudo 2>/dev/null
    umount -R "$TARGET" 2>/dev/null
    [ "${FDE:-no}" = yes ] && cryptsetup close "${CRYPT_NAME:-cryptroot}" 2>/dev/null
    [ -n "${SWAP_PART:-}" ] && swapoff "$SWAP_PART" 2>/dev/null
    exit "$_rc"
}
check_packages_exist() {
    # One unknown name makes apk refuse the entire transaction, and by then the
    # disk is already wiped and the base system installed (that is how a
    # "pam-devel" typo cost a full run). This only warns: a name can be a
    # virtual package that apk search -x does not report.
    command -v apk >/dev/null 2>&1 || return 0
    _missing=""
    for _p in $(package_list); do
        [ -n "$(apk search -x "$_p" 2>/dev/null)" ] || _missing="$_missing $_p"
    done
    if [ -n "$_missing" ]; then
        warn "these package names are not in the repository:$_missing"
        warn "they will be dropped from the transaction (a single unknown name makes apk refuse everything)"
    else
        info "all $(package_list | wc -w) package names resolve"
    fi
}

guard_previous_run() {
    # Running the installer twice on the same target used to fail halfway: the
    # old mounts and the open LUKS mapper were still there, so the second run
    # formatted a filesystem that was in use. Fail early instead.
    if mountpoint -q "$TARGET" 2>/dev/null; then
        die "$TARGET is already mounted (a previous run?): umount -R $TARGET and try again"
    fi
    if [ -d "$TARGET" ] && [ -n "$(ls -A "$TARGET" 2>/dev/null)" ] && ! mountpoint -q "$TARGET"; then
        die "$TARGET is not empty: clean it (rm -rf $TARGET/*) or choose another -t"
    fi
    if [ -e "/dev/mapper/${CRYPT_NAME:-cryptroot}" ]; then
        die "/dev/mapper/${CRYPT_NAME:-cryptroot} is already open: cryptsetup close ${CRYPT_NAME:-cryptroot}"
    fi
}

check_target() {
    # the deep half of -c: only meaningful once the disk is known
    [ -n "$DISK" ] || return 0
    [ -b "$DISK" ] || { warn "not a block device: $DISK"; return 1; }
    _gb=$(awk -v s="$(blockdev --getsize64 "$DISK" 2>/dev/null || echo 0)" 'BEGIN{printf "%.1f", s/1073741824}')
    _need=8
    if [ "${_gb%.*}" -lt "$_need" ]; then
        warn "disk is ${_gb}G; this install wants at least ${_need}G"
    else
        info "disk size ok: ${_gb}G (target: ${_need}G+)"
    fi
    case $BOOTLOADER in
        uki|efistub) _p=systemd-boot-ukify ;;
        systemd-boot) _p=systemd-boot ;;
        *) _p=grub ;;
    esac
    if apk search -x "$_p" >/dev/null 2>&1 && [ -z "$(apk search -x "$_p")" ]; then
        warn "package $_p not found in the repositories"
    else
        info "package $_p is available"
    fi
    [ -n "${FDE_PASS:-}" ] && [ ${#FDE_PASS} -lt 8 ] &&
        warn "FDE_PASS is shorter than 8 characters"
    return 0
}

write_install_summary() {
    # Leave a record of what was asked for and what actually landed. Without
    # this, diagnosing "I asked for luciole and got nothing" means scrolling
    # back through a console that is already gone.
    {
        echo "# chimera-install: effective answers"
        for _v in DESKTOP CHARAWC_DRIVER FILEMANAGER PREBUILT_REPO INITRAMFS \
                  BOOT_FALLBACK BOOTLOADER SECUREBOOT TWO_PHASE DROP_INITRAMFS_TOOLS; do
            eval "printf '%s=%s\n' \"$_v\" \"\${$_v}\""
        done
        echo
        echo "# what is actually installed"
        for _p in charawc neuswc neuwld luciole thunar xdg-desktop-portal \
                  xdg-desktop-portal-gtk sbctl systemd-boot-ukify; do
            if tchroot "apk info -e $_p >/dev/null 2>&1"; then
                echo "installed: $_p"
            else
                echo "missing:   $_p"
            fi
        done
        # booster comes from the prebuilt repository when it has it, and is
        # built from source otherwise
        if [ -x "$TARGET/usr/bin/booster" ]; then
            if tchroot "apk info -e booster >/dev/null 2>&1"; then
                echo "installed: booster (package)"
            else
                echo "installed: booster (built from source)"
            fi
        else
            echo "missing:   booster"
        fi
    } >"$TARGET/var/log/chimera-install.log" 2>&1 || true
    # the console log holds the warnings that explain the summary above
    [ -f "$LOG" ] && cp "$LOG" "$TARGET/var/log/chimera-install-console.log" 2>/dev/null || true
}

main() {
    # the log holds every non-secret answer, so it must not be world readable;
    # the chmod has to come after getopts, or -l left the user's file with the
    # umask permissions
    install_traps

    check_only=0
    while getopts "a:yl:t:ch" opt; do
        case $opt in
            a) ANSWERS=$OPTARG ;;
            y) YES=1 ;;
            l) LOG=$OPTARG ;;
            t) TARGET=$OPTARG ;;
            c) check_only=1 ;;
            h) _clean_exit=1; usage; exit 0 ;;
            *) usage; exit 1 ;;
        esac
    done
    : >"$LOG"
    chmod 600 "$LOG"
    log "chimera-install $VERSION started $(date -u '+%Y-%m-%dT%H:%M:%SZ')"

    preflight
    # answers come before the -c branch: without this, `-c -a file` checked a
    # disk it did not know (DISK empty made check_target a no-op)
    [ -n "$ANSWERS" ] && load_answers

    if [ "$check_only" = 1 ]; then
        check_target
        msg "environment check finished"
        info "disks:"
        list_disks | while IFS='|' read -r d s; do info "  $d  $s"; done
        info "repositories:"
        cat /usr/lib/apk/repositories.d/*.list /etc/apk/repositories.d/*.list 2>/dev/null |
            grep -E '^v3 ' | sed 's/^v3 //' | while read -r _u; do info "  $_u"; done
        info "iwd=$(apk search -x iwd | head -1) mksh=$(apk search -x mksh | head -1)"
        info "foot=$(apk search -x foot | head -1) sbctl=$(apk search -x sbctl | head -1)"
        info "ukify=$(apk search -x systemd-boot-ukify | head -1)"
        info "kernels: $(apk search -x linux-stable | head -1) / $(apk search -x linux-lts | head -1)"
        # a successful check is not an interruption: without this the EXIT trap
        # printed "interrupted, cleaning up" and unmounted $TARGET
        _clean_exit=1
        exit 0
    fi

    # Fetch and pin the repository key before the wizard: on a real laptop the
    # live image may not be online yet (Wi-Fi is not auto-connected), and the
    # generic "could not read the repository key name" used to appear only after
    # every question. A mismatch or missing key still aborts with the disk intact.
    [ -n "$PREBUILT_REPO" ] && prebuilt_check_key

    wizard
    summary
    check_packages_exist
    guard_previous_run

    wipe_disk
    partition_disk
    format_target
    mount_target
    bootstrap_system
    mount_pseudo
    install_packages
    configure_base
    write_crypttab
    write_fstab
    setup_zram
    # the microcode package drops /boot/<vendor>-ucode.img, and both initramfs
    # builders pick that file up: installing it after the image was built left
    # the first boot without microcode
    setup_microcode

    if [ "$TWO_PHASE" = yes ]; then
        # phase 1 has no Go toolchain by design; the initramfs-tools image is
        # what boots this kernel, and the booster image plus the final UKI are
        # built by ~/finish-chimera-setup.sh after the first reboot
        build_initramfs_tools
    elif [ "$INITRAMFS" = booster ]; then
        build_booster
    else
        build_initramfs_tools
    fi

    install_shell_extras
    setup_autologin
    setup_serial_getty
    install_wallpaper
    install_fastfetch
    install_kernel_refresh
    # keys must exist before install_bootloader signs the images; enrollment
    # happens later, inside sign_efi_files (single phase) or phase 2
    sbctl_ensure_keys
    install_bootloader
    [ "$TWO_PHASE" = yes ] && write_finish_script
    # the stack goes first: luciole wants the runtime and the
    # protocol headers the compositor brings, and the old order built mojito/chum
    # before swc.pc existed
    install_wayland_stack_prebuilt
    install_extras
    # after install_extras: rofi/mako configs exist by now, and wallust must not
    # be overwritten by the static fallbacks those steps write
    setup_wallust
    write_install_summary
    finalize
}

main "$@"
