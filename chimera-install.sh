#!/bin/sh
#
# chimera-install -- interactive Chimera Linux installer
#
# A single-file installer for a lean Chimera Linux system aimed at a
# pure-Wayland desktop (bswc / neuswc / neuwld), with:
#
#   * GPT partitioning (UEFI or BIOS), ext4 root, optional swap, optional zram
#   * optional full disk encryption (LUKS2, argon2id) with the console keymap
#     loaded before the passphrase prompt
#   * Booster initramfs built from source (initramfs-tools as fallback)
#   * three boot paths: GRUB, systemd-boot, or EFI stub + UKI
#     (with optional Secure Boot signing through sbctl)
#   * mksh as login shell, iwd + dhcpcd (or NetworkManager) for the network
#   * foot as the terminal
#   * optional source build of neuwld -> neuswc -> neuipc -> bswc, or the same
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
DRM_DRIVER="amdgpu"      # amdgpu|intel|nouveau
DESKTOP_SOURCE="git"     # git|cports
CPORTS=""                # path to a cports checkout (for DESKTOP_SOURCE=cports)
EXTRA_PKGS=""
TERMINAL_EMU="foot"
WALLPAPER_URL="https://upload.wikimedia.org/wikipedia/commons/2/27/Rudolf_Bacher_-_Erl%C3%B6st_-_222_-_%C3%96sterreichische_Galerie_Belvedere.jpg"
# photo used by the rofi theme (dotfiles); optional, the theme copes without it
ROFI_IMAGE_URL="https://raw.githubusercontent.com/JosiasPires/dotfiles/main/.config/rofi/images/brejo.jpg"
# pinned: the font is a release asset, not an apk
SPACEMONO_URL="https://github.com/ryanoasis/nerd-fonts/releases/download/v3.5.1/SpaceMono.zip"
WALLPAPER_FILE="/usr/share/backgrounds/bacher-erloest.jpg"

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
WALLUST="no"              # yes = build wallust and wire it to foot/thunar/blesh/starship
WALLPAPER="yes"           # no = do not download a wallpaper at all
WAYLAND_IMPL="libwayland" # libwayland|freeway
AUTOLOGIN="yes"           # yes (with FDE) = log in on tty1 automatically
ROFI="yes"                # app menu (packaged)
NOTIFIER="mako"           # mako|none (dunst is X11-only in Chimera and is gone)
MOJITO="yes"              # status bar, built from git with gmake
CHUM="yes"                # screen area selection for screenshots (git)
SWIV="yes"                # image viewer (git)
WAWA="yes"                # wallpaper setter (git)
SPACEMONO="yes"           # SpaceMono Nerd Font (release asset, not packaged)
ROFI_EMOJI="yes"          # rofi emoji picker (rofi script mode + wl-copy)
BROWSER="none"            # none|librewolf (super+f)
PPD="yes"                 # power-profiles-daemon (power-saver/balanced/performance)
WLR_RANDR="yes"           # wlr-randr (output mode/scale/rotation control)
SSHD="yes"                   # yes = enable sshd
SYSLOG="yes"                 # yes = enable syslog-ng (/var/log/messages)
NM_WIFI="iwd"                # iwd|wpa_supplicant (backend do NetworkManager)
EDITOR_BIN="nano"            # default editor (nano|vi|hx)
SCREENLOCK="yes"             # yes = build physlock (VT lock with PAM) + super+l
PORTALS="yes"                # yes = xdg-desktop-portal + the gtk backend
WIREGUARD="no"               # yes = wireguard-tools + openresolv (VPN client)
CPORTS_TEMPLATES="no"        # yes = write cports templates + build script into the target
EXTRAS_URL="https://raw.githubusercontent.com/alucard/chimera-install/main/extras"
# prebuilt bswc stack (built in CI, nothing compiled on the target). Defaults to
# the chimera-suckless overlay; override to use your own repository.
PREBUILT_REPO="https://josiaspires.github.io/chimera-install/apk/user/x86_64"
# Overridable from an answer file (PREBUILT_REPO=...) or by editing this line.
# If the repository publishes a valid APKINDEX.tar.gz, apk can add the packages
# by name and track them; otherwise the installer falls back to listing the
# directory through the GitHub API and installing the .apk files by URL.
PREBUILT_KEY=""              # optional explicit key URL; otherwise <repo>/keys/NAME decides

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

# ask <varname> <question> [default]
ask() {
    _var=$1
    _q=$2
    _d=${3-}
    if have_dialog; then
        # every prompt goes through dialog: a wizard that switches between the
        # blue TUI and a plain console line reads as two different programs
        REPLY=$(dialog --backtitle "chimera-install $VERSION" --title "chimera-install" \
            --inputbox "$_q" 10 72 "$_d" 3>&1 1>&2 2>&3 3>/dev/tty) ||
            die "aborted by user"
        [ -n "$REPLY" ] || REPLY=$_d
        [ -n "$REPLY" ] || die "$_q is required"
    elif [ -n "$_d" ]; then
        in_tty "$_q [$_d]: "
        [ -n "$REPLY" ] || REPLY=$_d
    else
        in_tty "$_q: "
        while [ -z "$REPLY" ]; do in_tty "$_q (required): "; done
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
  GRUB_SERIAL DESKTOP DRM_DRIVER DESKTOP_SOURCE CPORTS EXTRA_PKGS USER_NAME
  USER_GROUPS USER_SHELL ROOT_PASS USER_PASS DKEEP

Interactive answers are read from the terminal, so the installer can be piped:
  curl -fsSL URL | sh
EOF
}

load_answers() {
    [ -f "$ANSWERS" ] || die "answer file not found: $ANSWERS"
    # answer files edited on Windows arrive with CRLF, and a trailing CR in
    # FDE_PASS is a password nobody types correctly
    while IFS= read -r line; do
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
            TIMEZONE|KEYMAP|LOCALE|NETSTACK|GRUB_SERIAL|DESKTOP|DRM_DRIVER| \
            DESKTOP_SOURCE|CPORTS|EXTRA_PKGS|USER_NAME|USER_GROUPS|SBCTL_MS| \
            WALLPAPER_URL|USER_SHELL|ROOT_PASS|USER_PASS|DKEEP|DROP_INITRAMFS_TOOLS|BOOT_FALLBACK| \
            TWO_PHASE|FASTFETCH|BLE|STARSHIP|FILEMANAGER|WALLUST|WALLPAPER| \
            WAYLAND_IMPL|AUTOLOGIN|ROFI|NOTIFIER|MOJITO|CHUM|SWIV|WAWA| \
            SPACEMONO|EXTRAS_URL|PPD|WLR_RANDR|PORTALS|WIREGUARD|ROFI_EMOJI|BROWSER| \
            PREBUILT_REPO|PREBUILT_KEY|SSHD|SYSLOG|NM_WIFI|EDITOR|EDITOR_BIN|SCREENLOCK|CPORTS_TEMPLATES| \
            APK_CACHE_DEV|KERNEL_EXTRA|SCREEN_MODE)
                eval "$key=\$val"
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
        case $DESKTOP_SOURCE in
            git|prebuilt) ;;
            cports)
                # cbuild refuses to run as root, so this can never work inside
                # the installer. Failing here is honest; failing after the base
                # install (as it used to) wastes the whole run.
                die "DESKTOP_SOURCE=cports cannot run inside the installer: cbuild refuses to run as root.
     Use DESKTOP_SOURCE=prebuilt (fastest) or git, and answer yes to the
     cports templates question if you want the packaging setup in the target." ;;
            *) die "DESKTOP_SOURCE must be git or prebuilt" ;;
        esac
        case $FILEMANAGER in
            none|thunar) ;;
            luciole)
                # luciole is not in Chimera's repositories: only our prebuilt
                # overlay (or a manual cports build) can supply it
                [ "$DESKTOP" = yes ] || warn "luciole needs the wayland stack; the file manager option will be ignored"
                [ "$DESKTOP_SOURCE" = prebuilt ] || warn "luciole is only published in the prebuilt repository; with DESKTOP_SOURCE=$DESKTOP_SOURCE build it after the first boot: cports-build luciole"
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

    if [ "$DESKTOP_SOURCE" = prebuilt ]; then
        _dscan="Install the bswc Wayland stack (neuwld, neuswc, neuipc, bswc) from the prebuilt repository?"
    else
        _dscan="Build the bswc Wayland stack (neuwld, neuswc, neuipc, bswc) from source?"
    fi
    if yesno "$_dscan" "$DESKTOP"; then
        DESKTOP=yes
        menu "GPU driver" "Which DRM backend should neuwld use? (amd installs the\nnotjustamdgpu build, neuwld-amd)" "$DRM_DRIVER" \
            "auto|auto: any KMS device, accelerated or dumb (works in VMs)" \
            "amdgpu|AMD (radeonsi/amdgpu, needs mesa)" \
            "intel|Intel" \
            "nouveau|NVIDIA (open source)"
        DRM_DRIVER=$MENU_RESULT
        menu "Wayland stack source" "How should the compositor stack be built?" git \
            "git|clone and build from source (git.sr.ht / codeberg)" \
            "prebuilt|install .apk packages built in CI (no compiler, no sr.ht)"
        DESKTOP_SOURCE=$MENU_RESULT
        if [ "$DESKTOP_SOURCE" = cports ]; then
            ask CPORTS "Path to your cports checkout" "${CPORTS:-/home/user/cports}"
            # cbuild refuses to run as root, so cports only works from the
            # second phase, after the first boot
            TWO_PHASE=yes
            info "cports needs the two-phase install; phase 2 is written to ~/finish-chimera-setup.sh"
        fi
    else
        DESKTOP=no
    fi

    # Two-phase exists for one reason: cbuild refuses to run as root, so a
    # desktop built from source has to finish after the first boot. With the
    # prebuilt overlay there is nothing to defer, so the question is gone; the
    # answer-file key still works for the cports source path.

    if yesno "Install fastfetch with a customised Glenda ASCII logo?" "$FASTFETCH"; then
        FASTFETCH=yes
    else
        FASTFETCH=no
    fi

    msg "Shell: bash, with ble.sh (line editor) and starship (prompt)"
    yesno "Install ble.sh (bash line editor)?" "$BLE" && BLE=yes || BLE=no
    yesno "Install starship (prompt)?" "$STARSHIP" && STARSHIP=yes || STARSHIP=no

    menu "File manager" "Install a graphical file manager?" "$FILEMANAGER" \
        "thunar|Thunar (GTK3, X11 stack)" \
        "luciole|Luciole (Wayland, GLES; also the portal file picker)" \
        "none|none"
    FILEMANAGER=$MENU_RESULT

    yesno "Install wallust (colours generated from the wallpaper)?" "$WALLUST" && WALLUST=yes || WALLUST=no
    if [ "$WALLUST" = yes ] && ! yesno "Download a default wallpaper (the wallust source image)?" "$WALLPAPER"; then
        WALLPAPER=no
    fi

    menu "Wayland library" "Which libwayland implementation?" "$WAYLAND_IMPL" \
        "libwayland|libwayland (freedesktop, packaged)" \
        "freeway|freeway (shrub900, built from source)"
    WAYLAND_IMPL=$MENU_RESULT

    if [ "$DESKTOP" = yes ]; then
        msg "Extra tools (every one is optional)"
        yesno "rofi (application menu, super+a)?" "$ROFI" && ROFI=yes || ROFI=no
        menu "Notifications" "Which notification daemon?" "$NOTIFIER" \
            "mako|mako (Wayland-native, layer-shell, 112 KiB)" \
            "none|none"
        NOTIFIER=$MENU_RESULT
        yesno "mojito (status bar, built with gmake)?" "$MOJITO" && MOJITO=yes || MOJITO=no
        yesno "chum (drag to select a screen area, used by super+p)?" "$CHUM" && CHUM=yes || CHUM=no
        yesno "swiv (image viewer)?" "$SWIV" && SWIV=yes || SWIV=no
        yesno "wawa (wallpaper: fill/fit/spread/stretch/tile)?" "$WAWA" && WAWA=yes || WAWA=no
        yesno "SpaceMono Nerd Font? (release asset from nerd-fonts)" "$SPACEMONO" && SPACEMONO=yes || SPACEMONO=no
        [ "$ROFI" = yes ] && { yesno "rofi emoji picker? (needs wl-clipboard)" "$ROFI_EMOJI" && ROFI_EMOJI=yes || ROFI_EMOJI=no; }
        menu "Browser" "Which browser for super+f?" none \
            "none|no browser" \
            "librewolf|librewolf (Firefox fork, packaged in Chimera)"
        yesno "power-profiles-daemon (power/balanced/performance)?" "$PPD" && PPD=yes || PPD=no
        # wlr-randr cannot work here: libswc implements no zwlr_output_manager_v1,
        # so the mode has to be forced on the kernel cmdline
        _conns=$(ls /sys/class/drm 2>/dev/null | sed -n 's/^card[0-9]*-//p' | tr '\n' ' ')
        ask SCREEN_MODE "Screen mode (empty = the monitor's preferred).\nConnectors here: ${_conns:-none}\nFormat: CONNECTOR:WxH[@Hz], e.g. HDMI-A-1:1920x1080@60" ""
        yesno "screenlock (super+l; builds physlock, a VT lock with PAM)?" "$SCREENLOCK" && SCREENLOCK=yes || SCREENLOCK=no
        yesno "xdg-desktop-portal + gtk backend (file pickers, print dialogs)?" "$PORTALS" && PORTALS=yes || PORTALS=no
    fi

    msg "Services"
    yesno "sshd (remote login)?" "$SSHD" && SSHD=yes || SSHD=no
    yesno "syslog-ng (write /var/log/messages)?" "$SYSLOG" && SYSLOG=yes || SYSLOG=no
    yesno "wireguard-tools + openresolv (VPN client)?" "$WIREGUARD" && WIREGUARD=yes || WIREGUARD=no
    if [ "$NETSTACK" = networkmanager ]; then
        menu "NetworkManager wifi" "Which wifi backend for NetworkManager?" "$NM_WIFI" \
            "iwd|iwd" \
            "wpa_supplicant|wpa_supplicant"
        NM_WIFI=$MENU_RESULT
    fi
    ask EDITOR_BIN "Default editor" "$EDITOR_BIN"
    yesno "cports templates + cbuild (to build/patch the compositor, bar and terminal yourself)?" "$CPORTS_TEMPLATES" && CPORTS_TEMPLATES=yes || CPORTS_TEMPLATES=no
}

summary() {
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
keymap / locale  : $KEYMAP / $LOCALE
terminal         : $TERMINAL_EMU
root password    : $( [ -n "$ROOT_PASS" ] && echo set || echo '<empty!>')
user             : $_user (shell $USER_SHELL)
network          : $NETSTACK
wayland stack    : $DESKTOP$( [ "$DESKTOP" = yes ] && echo " ($DESKTOP_SOURCE, neuwld driver: $DRM_DRIVER)" )
file manager     : $FILEMANAGER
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
        if [ -z "$(blkid -o value -s TYPE "$APK_CACHE_DEV" 2>/dev/null)" ]; then
            mkfs.ext4 -q -F "$APK_CACHE_DEV" >>"$LOG" 2>&1 ||
                warn "could not format the apk cache device $APK_CACHE_DEV"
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
    [ "$BROWSER" = librewolf ] && _pkgs="$_pkgs librewolf"
    [ "$WLR_RANDR" = yes ] && _pkgs="$_pkgs wlr-randr"
    [ "$PORTALS" = yes ] && _pkgs="$_pkgs xdg-desktop-portal xdg-desktop-portal-gtk"
    [ "$WIREGUARD" = yes ] && _pkgs="$_pkgs wireguard-tools openresolv"
    # wallust is not packaged: it is a Rust program built from source.
    # Chimera splits rust and cargo into two packages -- installing only `rust`
    # leaves you without the cargo binary ("cargo: not found")
    # rust + cargo are separate packages, and cargo needs a C linker: Chimera
    # ships clang, not `cc`, so the linker has to be pointed at clang explicitly
    # the Rust toolchain is only needed when wallust is compiled here
    [ "$WALLUST" = yes ] && [ "$DESKTOP_SOURCE" != prebuilt ] &&
        _pkgs="$_pkgs rust cargo llvm-clang binutils"
    [ "$FASTFETCH" = yes ] && _pkgs="$_pkgs fastfetch"
    # wawa (wallpaper) is not in main: it comes from the prebuilt overlay or
    # from cports. wbg was dropped -- it needs wl_output.scale, which neuswc
    # does not send, and had to be patched to show anything.
    # installed but not enabled: the services are off by default (see
    # configure_base), so logs stay on the console and the clock is left alone.
    # Both are one "dinitctl enable" away if you want them.
    _pkgs="$_pkgs syslog-ng chrony"
    [ "$SSHD" = yes ] && _pkgs="$_pkgs openssh"
    # cports Usage.md: cbuild needs python3, apk-tools, git and bwrap, and the
    # metapackage for a Chimera build host is base-cbuild-host. Without it
    # cports-build can do nothing, so CPORTS_TEMPLATES=yes brings it along.
    # cbuild needs the host tools (base-cbuild-host) and a template linter
    # (ruff); cbuild itself is a script inside a cports checkout, cloned on the
    # first `cports-build` run.
    [ "$CPORTS_TEMPLATES" = yes ] && _pkgs="$_pkgs base-cbuild-host ruff"
    case $EDITOR_BIN in
        nano) : ;;
        *) _pkgs="$_pkgs $EDITOR_BIN" ;;
    esac
    if [ "$NETSTACK" = networkmanager ] && [ "$NM_WIFI" = wpa_supplicant ]; then
        _pkgs="$_pkgs wpa_supplicant"
    fi
    # physlock is built from source (not packaged): a C program that needs PAM.
    # The names are checked against the index first -- "pam-devel" does not
    # exist in Chimera (it is linux-pam-devel) and one unknown name aborts the
    # whole apk transaction, which is how a feature test died after 4 minutes.
    if [ "$SCREENLOCK" = yes ]; then
        # linux-pam-devel and elogind-devel supply pam_appl.h, pam_misc.h and
        # sd-login.h (elogind installs the later under systemd/ as well);
        # linux-headers gives linux/vt.h
        for _p in clang git bmake linux-pam-devel elogind-devel linux-headers; do
            if [ -n "$(apk search -x "$_p" 2>/dev/null)" ]; then
                _pkgs="$_pkgs $_p"
            else
                warn "package $_p not found in the repositories; the physlock build will fail"
            fi
        done
    fi

    [ "$FDE" = yes ] && _pkgs="$_pkgs cryptsetup cryptsetup-scripts"
    [ "$ZRAM" = yes ] && _pkgs="$_pkgs util-linux-zramctl"

    case $NETSTACK in
        iwd) _pkgs="$_pkgs iwd iwd-dinit dhcpcd" ;;
        networkmanager) _pkgs="$_pkgs networkmanager networkmanager-dinit" ;;
    esac

    _pkgs="$_pkgs dialog curl git htop"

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
    ln -sf "/usr/lib/dinit.d/$_s" "$TARGET/etc/dinit.d/boot.d/$_s" 2>/dev/null ||
        ln -sf "$_f" "$TARGET/etc/dinit.d/boot.d/$_s"
    info "service enabled: $_s (manual symlink)"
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

    # console keymap: console-setup uses /etc/default/keyboard
    cat >"$TARGET/etc/default/keyboard" <<EOF
# written by chimera-install
# KMAP is a *console* keymap (br-abnt2.map.gz). XKBLAYOUT is a different
# namespace and must not be derived from it blindly; map the few layouts that
# can be derived reliably and leave the rest commented out.
KMAP=$KEYMAP
XKBVARIANT=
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
        set_password root "$ROOT_PASS"
    fi

    if [ -n "$USER_NAME" ]; then
        tchroot "useradd -m -g users -G '$USER_GROUPS' -s '$USER_SHELL' '$USER_NAME'" ||
            warn "useradd failed (user may already exist)"
        set_password "$USER_NAME" "$USER_PASS"
    fi

    # dinit: enabling a service means linking it into /etc/dinit.d/boot.d
    _svc_dir="$TARGET/etc/dinit.d/boot.d"
    mkdir -p "$_svc_dir"
    # syslog-ng and chrony are installed but deliberately NOT enabled: on this
    # stack nothing needs a log daemon (the bswc launcher falls back to
    # /tmp/bswc.log when /dev/log is missing) and the clock is not worth
    # 7 MB of RSS. Enable them with "dinitctl enable syslog-ng|chrony".
    if [ "$SYSLOG" = yes ]; then
        enable_service syslog-ng
        info "syslog-ng enabled, logs in /var/log/messages"
    else
        info "syslog-ng left disabled (SYSLOG=yes to enable it)"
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
    case $NETSTACK in
        iwd) enable_service iwd; enable_service dhcpcd ;;
        networkmanager) enable_service networkmanager ;;
    esac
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
    if [ "$DESKTOP_SOURCE" = prebuilt ] && [ -n "$PREBUILT_REPO" ]; then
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

    # the rescue image has to exist for the fallback boot entry to mean anything
    ensure_fallback_initrd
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
    # forced mode: libswc always takes the connector's preferred one, so the only
    # way to pick another is here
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
# Two-phase install: everything that needs a compiler (booster, and cports when
# DESKTOP_SOURCE=cports) is deferred to a script the user runs after the first
# boot. It exists because cbuild refuses to run as root and because the base
# install does not need Go.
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
# optional: bswc wayland stack
# ---------------------------------------------------------------------------
install_wayland_stack() {
    [ "$DESKTOP" = yes ] || return 0

    if [ "$DESKTOP_SOURCE" = cports ]; then
        install_wayland_stack_cports
        return 0
    fi
    if [ "$DESKTOP_SOURCE" = prebuilt ]; then
        install_wayland_stack_prebuilt
        return 0
    fi

    msg "Building the bswc Wayland stack from source"

    _deps="wayland wayland-protocols libinput libxkbcommon pixman libdrm \
    udev-libs udev-devel mesa mesa-dri mesa-libgallium mesa-devel \
    fontconfig freetype \
    fontconfig-devel freetype-devel \
    fonts-dejavu llvm-clang binutils bmake meson ninja pkgconf git \
    wayland-devel libinput-devel libxkbcommon-devel pixman-devel libdrm-devel \
    zlib-ng-compat-devel"
    # freeway replaces libwayland and is built with BSD make
    [ "$WAYLAND_IMPL" = freeway ] && _deps="$_deps libexpat-devel bmake wayland-protocols"
    for _d in $_deps; do
        tchroot "apk add '$_d'" && info "dep ok: $_d" ||
            warn "could not install build dependency '$_d'"
    done

    # mesa-devel is not optional: neuwld's amdgpu backend (notjustamdgpu branch)
    # links against gbm/egl/glesv2 and renders through EGL, so its meson setup
    # fails without those .pc files
    _src=/usr/local/src
    tchroot "mkdir -p $_src"

    msg "  -> neuwld"
    # neuwld has three branches: main (intel, nouveau), amdgpu (unmaintained now)
    # and notjustamdgpu, which is main + amdgpu -- the one to use on AMD
    _nw_branch=""
    [ "$DRM_DRIVER" = amdgpu ] && _nw_branch="--branch notjustamdgpu"
    tclone "$_src" neuwld https://git.sr.ht/~shrub900/neuwld "$_nw_branch" ||
        die "could not clone neuwld (sr.ht refused 4 times)"
    # The Alpine-era guide tells AMD users to switch to the `amdgpu` branch, but
    # that guide is old: try `main` first and only fall back to the branch when
    # main does not know the driver (it is a frozen fork, main keeps moving).
    # the option is "drivers" (an array), and neuwld always links dumb.c:
    # wld_drm_create_context() falls back to the dumb DRM driver when no
    # accelerated driver matches (and WLD_DRM_DUMB=1 forces it), so virtio-gpu,
    # qxl and other generic KMS devices work too
    case $DRM_DRIVER in
        auto) _meson_args="-Ddrivers=auto" ;;
        *) _meson_args="-Ddrivers=$DRM_DRIVER" ;;
    esac
    # -Ddrivers=auto picks every backend available in the branch, so the build
    # works on main (intel/nouveau), on notjustamdgpu (plus amdgpu) and on any
    # other KMS device through the dumb fallback. Naming a driver explicitly
    # fails on branches that do not carry it (main has no amdgpu choice).
    tchroot "cd $_src/neuwld && meson setup build --prefix=/usr $_meson_args && ninja -C build && meson install -C build" ||
        die "neuwld build failed"

    msg "  -> neuswc"
    tclone "$_src" neuswc https://git.sr.ht/~shrub900/neuswc ||
        die "could not clone neuswc (sr.ht refused 4 times)"
    # xwayland defaults to "auto" and would be enabled if xwayland.pc exists;
    # this stack is Wayland only by design
    tchroot "cd $_src/neuswc && meson setup build --prefix=/usr -Dxwayland=disabled && ninja -C build && meson install -C build" ||
        die "neuswc build failed"

    msg "  -> neuipc"
    tclone "$_src" neuipc https://codeberg.org/binkd/neuipc ||
        die "could not clone neuipc"
    tchroot "cd $_src/neuipc && meson setup build --prefix=/usr && ninja -C build && meson install -C build" ||
        die "neuipc build failed"

    msg "  -> bswc"
    tclone "$_src" bswc https://codeberg.org/binkd/bswc ||
        die "could not clone bswc"
    # DERIVE=1 both drops the X11 packages and adds -static, and Chimera ships
    # no static libs; clearing PKGS_X11 gives a dynamic build with no X11 bridge.
    # The Makefile has no install target either, so install the binaries by hand.
    tchroot "cd $_src/bswc && bmake CC=clang PKGS_X11=" || die "bswc build failed"
    tchroot "cd $_src/bswc && install -Dm755 bswc /usr/bin/bswc && install -Dm755 bswcctl /usr/bin/bswcctl" ||
        die "could not install bswc"
    # the config itself is written to ~/.config by finish_wayland_stack

    finish_wayland_stack
}

# Prebuilt path: the bswc stack as .apk packages built in CI. Nothing is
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
    if tchroot "apk add $_trust --repository '$_lbase' luciole" 2>/dev/null; then
        info "luciole installed from $_lbase"
    else
        warn "luciole is not in $_base yet; build it later with: cports-build luciole"
    fi
}

# Install from the prebuilt overlay, tolerating names it does not have yet.
# apk refuses the whole transaction when one name is unknown, and the overlay
# can lag behind this script (a package added here, published by the next CI
# run), which used to abort an install that was otherwise fine.
# Instala a chave do repositório prebuilt no alvo e deixa o resultado em
# _PB_TRUST ("" = confiável, "--allow-untrusted" = sem chave).
#
# Roda no máximo uma vez por instalação, e de propósito antes do primeiro uso:
# booster e wallust são instalados ANTES do passo do stack, que era quem baixava
# a chave -- por isso eles caíam em "untrusted signature" mesmo com o índice
# assinado. Idempotente, para poder ser chamada de qualquer um dos passos.
_PB_KEY_DONE=no
_PB_REPO_SAVED=""
prebuilt_install_key() {
    [ "$_PB_KEY_DONE" = yes ] && return 0
    _PB_TRUST="--allow-untrusted"
    _pkbase=$PREBUILT_REPO
    # apk casa a assinatura com um arquivo de chave cujo nome é o que ele lê no
    # índice, então o nome é publicado ao lado das chaves (/NAME) e o arquivo é
    # salvo exatamente com ele. Tudo dentro do alvo: o fetch do live pode falhar
    # calado, e o Chimera guarda as chaves em /usr/lib/apk/keys, não em /etc.
    _keys="${_pkbase%/user/*}/keys"
    _kname=""
    if [ -n "$PREBUILT_KEY" ]; then
        _kname=${PREBUILT_KEY##*/}
        _kurl=$PREBUILT_KEY
    else
        # curl chega com o conjunto de pacotes; fetch (chimerautils) cobre a
        # janela em que a chave é buscada antes de o curl existir
        _kname=$(tchroot_out "curl -fsSL '$_keys/NAME' 2>/dev/null || fetch -qo - '$_keys/NAME'" 2>/dev/null |
                 tr -d '\r' | head -1)
        _kurl="$_keys/$_kname"
    fi
    if [ -n "$_kname" ] &&
       tchroot "mkdir -p /usr/lib/apk/keys && { curl -fsSL -o '/usr/lib/apk/keys/$_kname' '$_kurl' || fetch -qo '/usr/lib/apk/keys/$_kname' '$_kurl'; }"; then
        _PB_TRUST=""
        info "repository key installed: /usr/lib/apk/keys/$_kname"
    else
        warn "no repository key: the overlay is installed untrusted"
    fi
    _PB_KEY_DONE=yes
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
                neuwld|neuswc|neuipc|bswc)
                    die "the prebuilt repository does not carry $_pm; point PREBUILT_REPO at a repository that has the stack" ;;
            esac
            warn "not in the prebuilt repository yet (skipping): $_pm"
            _pal=$(printf '%s\n' $_pal | grep -vx "$_pm" | tr '\n' ' ')
        done
    done
    return 1
}

# qual é a GPU: o pacote `neuwld` publicado vem da main (intel + nouveau) e
# num AMD o compositor fica sem aceleração, então a variante `neuwld-amd`
# (branch notjustamdgpu) é escolhida aqui. Lê o vendor PCI do que o kernel
# expôs em /sys/class/drm.
gpu_vendor() {
    _gv=""
    for _d in /sys/class/drm/card*/device/vendor; do
        [ -r "$_d" ] || continue
        _gv=$(cat "$_d" 2>/dev/null)
        case $_gv in
            0x1002) echo amd; return 0 ;;
            0x10de) echo nvidia; return 0 ;;
            0x8086) echo intel; return 0 ;;
        esac
    done
    echo unknown
}

install_wayland_stack_prebuilt() {
    msg "Installing the bswc stack from prebuilt packages"
    # asking for the amdgpu build on a machine without an AMD GPU is a dead end:
    # neuwld-amd has no backend for virtio_gpu (vendor 0x1af4) or for anything
    # else, and the compositor then has nothing to open
    if [ "$DRM_DRIVER" = amdgpu ] && [ "$(gpu_vendor)" != amd ]; then
        warn "DRM_DRIVER=amdgpu but this machine reports no AMD GPU ($(gpu_vendor)):"
        warn "neuwld-amd cannot drive it; use auto (or intel/nouveau) instead"
    fi
    # _base keeps the arch directory: the index URL, the GitHub API listing and
    # the direct .apk URLs all live under it. _repo drops it because apk appends
    # /<arch> itself when the URL is used as a repository.
    _base=$PREBUILT_REPO
    _repo=$(prebuilt_base)
    # main (intel/nouveau) é o pacote padrão; a variante AMD é a mesma
    # biblioteca construída da branch notjustamdgpu
    _nwpkg="neuwld"
    case $DRM_DRIVER in
        amdgpu) _nwpkg="neuwld-amd" ;;
        auto) [ "$(gpu_vendor)" = amd ] && _nwpkg="neuwld-amd" ;;
    esac
    _pk="$_nwpkg neuswc neuipc bswc"
    [ "$MOJITO" = yes ] && _pk="$_pk mojito"
    [ "$CHUM" = yes ] && _pk="$_pk chum"
    [ "$SWIV" = yes ] && _pk="$_pk swiv"
    { [ "$WAWA" = yes ] || [ "$WALLPAPER" = yes ]; } && _pk="$_pk wawa"

    # a chave já pode ter sido instalada por booster/wallust; a função é
    # idempotente e é ela quem decide entre confiar e --allow-untrusted
    prebuilt_install_key
    _trust="$_PB_TRUST"

    # Try the repository first and let apk answer. The old version downloaded
    # the index, sniffed it with tar/adbdump and grepped for .SIGN before
    # an older overlay may not carry the AMD variant: install it on its own and
    # fall back to the main package instead of ending up without neuwld at all
    if [ "$_nwpkg" = neuwld-amd ]; then
        if prebuilt_add "neuwld-amd" "$_repo" "$_trust"; then
            info "neuwld-amd installed (notjustamdgpu: intel, nouveau and amdgpu)"
        else
            warn "neuwld-amd is not in the repository; using neuwld (no AMD backend)"
            _pk="neuwld${_pk#neuwld-amd}"
        fi
    fi

    # trusting apk to do the same -- and when any of that sniffing failed it
    # took the .apk-listing fallback, which needs a gh-pages branch that an
    # Actions-deployed Pages site does not have.
    if prebuilt_add "$_pk" "$_repo" "$_trust"; then
        if [ -z "$_trust" ]; then
            info "installed from the signed repository $_base: $_pk"
        else
            info "installed from $_base (untrusted): $_pk"
        fi
        install_luciole_prebuilt
        finish_wayland_stack
        return 0
    fi
    if [ -z "$_trust" ] && prebuilt_add "$_pk" "$_repo" "--allow-untrusted"; then
        warn "the repository key did not verify; installed untrusted from $_base"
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

install_wayland_stack_cports() {
    msg "Building the bswc Wayland stack with cports"
    # cbuild exits on purpose when euid == 0 ("running as root interferes with
    # the sandbox functionality", cports/src/early.py) and it needs bwrap, which
    # cannot work inside this chroot. The templates are still shipped: build them
    # as a normal user after the first boot.
    die "DESKTOP_SOURCE=cports cannot run inside the installer: cbuild refuses to run as root. Use DESKTOP_SOURCE=git, or after the first boot run: cd /path/to/cports && ./cbuild user/neuwld user/neuswc user/neuipc user/bswc"
    [ -n "$CPORTS" ] || die "DESKTOP_SOURCE=cports needs CPORTS=<path to a cports checkout>"
    tchroot "[ -d '$CPORTS' ]" || die "cports checkout not found at $CPORTS"
    tchroot "command -v cbuild" || die "cbuild is missing in the target: apk add base-cbuild-host"
    for _p in user/neuwld user/neuswc user/neuipc user/bswc; do
        info "cbuild $_p"
        tchroot "cd '$CPORTS' && ./cbuild '$_p'" || die "cbuild failed for $_p"
    done
    tchroot "apk add neuwld neuswc neuipc bswc" ||
        warn "install the built packages from '$CPORTS/packages/user' manually"
    finish_wayland_stack
}

# wallpaper: fetched at install time so the target does not need a browser
# libwayland replacement, built from source (https://git.sr.ht/~shrub900/freeway)
# sr.ht and codeberg occasionally refuse connections (HTTP 418 / reset); a single
# failed clone used to abort the whole install. Retry a few times before giving up.
tclone() { # <cd dir> <dest name> <url> [branch]
    _tc=0
    while [ "$_tc" -lt 3 ]; do
        # $4 is optional (branch); with `set -u` a bare $4 aborts the install.
        # The low-speed settings make git give up on a stalled transfer instead
        # of hanging forever: sr.ht accepts the connection and then says nothing,
        # which is what made a retry loop look like an endless build.
        tchroot "cd $1 && rm -rf $2 && git -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=25 clone --depth 1 ${4:-} $3 $2" && return 0
        _tc=$((_tc + 1))
        [ "$_tc" -ge 3 ] && return 1
        warn "clone of $2 failed, retrying ($_tc/2)"
        sleep 5
    done
    return 1
}

install_wayland_impl() {
    [ "$WAYLAND_IMPL" = freeway ] || return 0
    msg "Building freeway (libwayland replacement)"
    tclone /usr/local/src freeway https://git.sr.ht/~shrub900/freeway ||
        warn "could not clone freeway, keeping libwayland"; return 0
    tchroot "cd /usr/local/src/freeway && bmake && bmake install" ||
        die "freeway build failed"
    info "freeway installed (wayland-client/server provided by it)"
}

# bash + ble.sh + starship
install_shell_extras() {
    if [ "$BLE" = yes ]; then
        msg "Installing ble.sh"
        # `gmake install` is how upstream ships it, and gmake is not in the base
        # system: without it the install step failed with "gmake: not found"
        # and the shell silently fell back to a plain prompt
        tchroot "apk info -e gmake >/dev/null 2>&1 || apk add gmake" >/dev/null 2>&1 || true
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
    ble-attach
fi

command -v starship >/dev/null 2>&1 && eval "$(starship init bash)"

alias ls='ls --color=auto'
alias ll='ls -lah'
alias grep='grep --color=auto'

# wallust writes these when it runs; they are optional
[ -f "$HOME/.config/wallust/sequences.sh" ] && . "$HOME/.config/wallust/sequences.sh"
BASHRC

    # autologin on tty1 jumps straight into the compositor
    if [ "$AUTOLOGIN" = yes ]; then
        cat >"$TARGET$_h/.bash_profile" <<'BASHP'
# written by chimera-install: no display manager, start the compositor on tty1
[ -f "$HOME/.bashrc" ] && . "$HOME/.bashrc"
if [ "$(tty)" = /dev/tty1 ] && [ -z "${WAYLAND_DISPLAY:-}" ] && [ -x "$HOME/start-bswc.sh" ]; then
    # NOT exec: if the compositor cannot start, exec ends the shell, the getty
    # starts a new session and it loops -- with the reason scrolling away faster
    # than anyone can read it. Running it in place leaves a shell on tty1.
    "$HOME/start-bswc.sh"
fi
BASHP
        chmod 644 "$TARGET$_h/.bash_profile"
    fi
    tchroot "chown -R '$USER_NAME' '$_h'" 2>/dev/null || true
    info "shell config written to $_h/.bashrc"
}

# wallust: generate colour schemes from the wallpaper and push them into the
# programs that read a generated file
install_wallust() {
    [ "$WALLUST" = yes ] || return 0
    # wallust is published in the prebuilt overlay: a cargo build pulls the whole
    # Rust toolchain into the target and takes minutes, for a 2 MB binary
    _wgot=no
    if [ "$DESKTOP_SOURCE" = prebuilt ] && [ -n "$PREBUILT_REPO" ] && tchroot "command -v apk >/dev/null 2>&1"; then
        msg "Installing wallust from the prebuilt repository"
        prebuilt_install_key
        if prebuilt_add "wallust" "$(prebuilt_base)" "$_PB_TRUST"; then
            _wgot=yes
        else
            warn "wallust is not in the prebuilt repository; building it from source"
        fi
    fi
    if [ "$_wgot" = no ]; then
        msg "Building wallust"
        tchroot "cd /usr/local/src && rm -rf wallust && git clone --depth 1 https://codeberg.org/explosion-mental/wallust" || {
            warn "could not clone wallust, skipping it"; return 0; }
        tchroot "cd /usr/local/src/wallust && CARGO_TARGET_X86_64_UNKNOWN_LINUX_MUSL_LINKER=clang CC=clang cargo build --release" ||
            warn "wallust build failed (cargo), skipping it"; return 0
        tchroot "install -Dm755 /usr/local/src/wallust/target/release/wallust /usr/bin/wallust" || {
            warn "could not install wallust"; return 0; }
    fi

    _h=""
    if [ -n "$USER_NAME" ]; then
        _h=$(tchroot_out "eval echo ~$USER_NAME" | tr -d '\r')
    fi
    [ -n "$_h" ] || _h=/root

    mkdir -p "$TARGET$_h/.config/wallust/templates" "$TARGET$_h/.config/foot" \
             "$TARGET$_h/.config/gtk-3.0" "$TARGET$_h/.config/rofi" \
             "$TARGET$_h/.config/dunst" "$TARGET$_h/.config/wallust"

    # foot: an include file with the [colors] section
    cat >"$TARGET$_h/.config/wallust/templates/foot.ini" <<'T'
[colors]
background={{background}}
foreground={{foreground}}
regular0={{color0}}
regular1={{color1}}
regular2={{color2}}
regular3={{color3}}
regular4={{color4}}
regular5={{color5}}
regular6={{color6}}
regular7={{color7}}
bright0={{color8}}
bright1={{color9}}
bright2={{color10}}
bright3={{color11}}
bright4={{color12}}
bright5={{color13}}
bright6={{color14}}
bright7={{color15}}
T

    # starship: a palette block the prompt reads
    cat >"$TARGET$_h/.config/wallust/templates/starship.toml" <<'T'
[palettes.wallust]
bg = "{{background}}"
fg = "{{foreground}}"
red = "{{color1}}"
green = "{{color2}}"
yellow = "{{color3}}"
blue = "{{color4}}"
magenta = "{{color5}}"
cyan = "{{color6}}"
T

    # GTK3 (Thunar): override the theme colours
    cat >"$TARGET$_h/.config/wallust/templates/gtk.css" <<'T'
@define-color theme_bg_color {{background}};
@define-color theme_fg_color {{foreground}};
@define-color theme_base_color {{background}};
@define-color theme_text_color {{foreground}};
@define-color theme_selected_bg_color {{color4}};
@define-color theme_selected_fg_color {{background}};
T

    # bash/ble.sh: a snippet that .bashrc sources
    cat >"$TARGET$_h/.config/wallust/templates/sequences.sh" <<'T'
# generated by wallust, sourced from .bashrc
export WALLUST_BG='{{background}}'
export WALLUST_FG='{{foreground}}'
export WALLUST_ACCENT='{{color4}}'
T

    # variable names must match the dotfiles theme (adi1090x layout)
cat >"$TARGET$_h/.config/wallust/templates/roficolors.rasi" <<'T'
* {
    font:           "SpaceMono Nerd Font 10";
    background:     #{{background}};
    background-alt: #{{color0}};
    foreground:     #{{foreground}};
    selected:       #{{color5}};
    active:         #{{foreground}};
    urgent:         #{{color2}};
}
T

    cat >"$TARGET$_h/.config/wallust/templates/dunstrc" <<'T'
[global]
    font = SpaceMono Nerd Font 10
    frame_width = 1
    frame_color = "#{{color4}}"
    corner_radius = 5
    offset = 15x25
    gap_size = 5
    width = 320
    origin = top-right
    background = "#{{background}}ee"
    foreground = "#{{foreground}}"
    format = "<b>%a</b>\n%s"

[urgency_normal]
    frame_color = "#{{color2}}"

[urgency_critical]
    frame_color = "#{{color1}}"
    timeout = 0
T

    # wallust has exactly one [templates] table: an earlier build also wrote a
    # top-level `templates = "dir"` line, which makes the TOML invalid
    # (duplicate key) and wallust refuses to start. `template` is a path
    # relative to ~/.config/wallust/, and the files live under templates/.
    cat >"$TARGET$_h/.config/wallust/wallust.toml" <<'T'
# written by chimera-install -- run: wallust run ~/wallpaper.jpg
[templates]
foot      = { template = "templates/foot.ini",       target = "~/.config/foot/colors.ini" }
rofi      = { template = "templates/roficolors.rasi", target = "~/.config/rofi/colors.rasi" }
dunst     = { template = "templates/dunstrc",        target = "~/.config/dunst/dunstrc" }
mako      = { template = "templates/mako.conf",       target = "~/.config/mako/config" }
gtk       = { template = "templates/gtk.css",        target = "~/.config/gtk-3.0/gtk.css" }
starship  = { template = "templates/starship.toml",  target = "~/.config/wallust/starship-palette.toml" }
shell     = { template = "templates/sequences.sh",   target = "~/.config/wallust/sequences.sh" }
T

    # mako has no include, so its wallust template carries the whole file: the
    # layout stays put and only the colours follow the wallpaper
    cat >"$TARGET$_h/.config/wallust/templates/mako.conf" <<'T'
font=SpaceMono Nerd Font 10
background-color={{background}}
text-color={{foreground}}
border-color={{color4}}
border-size=1
border-radius=5
width=320
margin=25
padding=10
anchor=top-right
default-timeout=5000
max-visible=5

[urgency=critical]
border-color={{color1}}
default-timeout=0
T

    # foot only reads it if the include is there
    if [ ! -f "$TARGET$_h/.config/foot/foot.ini" ]; then
        printf 'include=%s/.config/foot/colors.ini\n' "$_h" >"$TARGET$_h/.config/foot/foot.ini"
    fi
    tchroot "chown -R '$USER_NAME' '$_h'" 2>/dev/null || true
    info "wallust: run 'wallust run <wallpaper>' to recolour foot, thunar, bash and starship"
}

# FDE + autologin: no display manager, getty logs the user in on tty1 and the
# shell starts the compositor
setup_autologin() {
    [ "$AUTOLOGIN" = yes ] && [ -n "$USER_NAME" ] || return 0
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

    # A getty on the serial console too. Without it a headless install (or a VM
    # with no display) ends with no way to log in at all: tty1 has the autologin
    # and the kernel console goes to the last console= argument.
    if kernel_cmdline | grep -q 'ttyS0'; then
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
    fi

    # bswc needs a DRM render node; without one it dies with "Could not
    # determine render node path" and the tty1 autologin loops (getty restarts
    # the session each time it exits). Warn instead of shipping a desktop that
    # cannot start.
    if [ -n "$(find /dev/dri -name 'renderD*' 2>/dev/null | head -1)" ]; then
        info "DRM render node found"
    else
        warn "no /dev/dri/renderD* on this machine: bswc cannot start (it needs a DRM render node)"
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
        mkdir -p "$TARGET$_h/.config/rofi/images"
        # The look comes from the dotfiles: config.rasi (modes + keys) ends with
        # `@theme "theme"`, theme.rasi is the adi1090x layout, colors.rasi holds
        # the palette (rewritten by wallust). All embedded, no network needed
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
    background-image:            url("~/.config/rofi/images/brejo.jpg", width);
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
        cat >"$TARGET$_h/.config/rofi/colors.rasi" <<'RASICOL'
* {
    font:                        "SpaceMono Nerd Font 10";
    background:                  #282828;
    background-alt:              #3C3836;
    foreground:                  #D4BE98;
    selected:                    #D3869B;
    active:                      #D4BE98;
    urgent:                      #A9B665;
}
RASICOL
        # the theme paints the entry bar with a photo; without it, drop the line
        # instead of leaving rofi with a blank band
        fetch -q -o "$TARGET$_h/.config/rofi/images/brejo.jpg" \
            "$ROFI_IMAGE_URL" 2>/dev/null || true
        if [ ! -s "$TARGET$_h/.config/rofi/images/brejo.jpg" ]; then
            sed_inplace "$TARGET$_h/.config/rofi/theme.rasi" \
                -e 's|^\s*background-image:.*$||'
            warn "rofi photo not downloaded, the entry bar will be plain"
        fi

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
            # -modi at launch time (see the bswc binding below)
            cat >"$TARGET$_h/.local/bin/emoji" <<'EMOJIWRAP'
#!/bin/sh
# open the emoji picker directly
exec rofi -modi "emoji:$HOME/.local/bin/rofi-emoji" -show emoji
EMOJIWRAP
            chmod 755 "$TARGET$_h/.local/bin/emoji"
            tchroot "chown -R $USER_NAME: '$TARGET$_h/.local/share/rofi-emoji' '$TARGET$_h/.local/bin/rofi-emoji'" || true
            info "rofi emoji mode: super+a opens rofi, the emoji tab copies to the clipboard"
        fi

    fi

    case $NOTIFIER in
        mako)
            # dunst 1.13 as packaged in Chimera is X11-only: it aborts with
            # "Cannot open X11 display / Couldn't initialize X11 output" on a
            # pure Wayland compositor. mako is Wayland-native (layer-shell),
            # 112 KiB installed against dunst's 245 KiB, and the session no
            # longer has to start a daemon nobody launched before.
            msg "mako (notifications)"
            tchroot "apk add mako" || warn "could not install mako"
            mkdir -p "$TARGET$_h/.config/mako"
            cat >"$TARGET$_h/.config/mako/config" <<'MAKO'
# written by chimera-install -- same look as the dunstrc it replaces:
# 320px wide, 1px border, 5px radius, top-right, SpaceMono 10, the same palette
font=SpaceMono Nerd Font 10
background-color=#242424ee
text-color=#D4BE98
border-color=#7DAEA3
border-size=1
border-radius=5
width=320
margin=25
padding=10
anchor=top-right
default-timeout=5000
max-visible=5

[urgency=critical]
border-color=#EA6962
default-timeout=0
MAKO
            info "mako config written (super+... uses the same palette)"
            ;;
        dunst)
            msg "dunst (X11 only: does not work without an X display)"
            tchroot "apk add dunst" || warn "could not install dunst"
            mkdir -p "$TARGET$_h/.config/dunst"
            cat >"$TARGET$_h/.config/dunst/dunstrc" <<'DUNST'
[global]
    font = SpaceMono Nerd Font 10
    frame_width = 1
    frame_color = "#7DAEA3"
    corner_radius = 5
    offset = 15x25
    gap_size = 5
    width = 320
    origin = top-right
    background = "#242424ee"
    foreground = "#D4BE98"
    format = "<b>%a</b>\n%s"

[urgency_normal]
    frame_color = "#89B482"

[urgency_critical]
    frame_color = "#EA6962"
    timeout = 0
DUNST
            ;;
    esac

    # --- built from git ---
    if [ "$MOJITO" = yes ]; then
        # mojito itself comes from the prebuilt overlay; this block only writes
        # the bar script that feeds it
        msg "mojito (status bar)"
        # the bar script mirrors the waybar layout from the reference dotfiles
        mkdir -p "$TARGET$_h/bin"
        # embedded: the old version fetched $EXTRAS_URL, which does not exist
        cat >"$TARGET$_h/bin/bar.sh" <<'BARSH'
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
BARSH
        chmod 755 "$TARGET$_h/bin/bar.sh"
    fi

    if [ "$CHUM" = yes ]; then
        # chum comes from the overlay; the screenshot script it drives needs
        # imagemagick to crop
        msg "chum (screen area selection)"
        tchroot "apk add imagemagick" 2>/dev/null ||
            warn "imagemagick missing (needed by the screenshot script)"
    fi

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

    # screenshot scripts (swcsnap ships with neuswc, chum is only needed for
    # the area selection)
    mkdir -p "$TARGET$_h/bin"
    cat >"$TARGET$_h/bin/fullscreenshot.sh" <<'SH'
#!/bin/sh
set -u
OUT=${1:-"$HOME/Pictures/screenshots/$(date +%Y-%m-%dT%H-%M-%S).png"}
TMP="${TMPDIR:-/tmp}/swcsnap-$$.ppm"
mkdir -p "$(dirname "$OUT")"
command -v swcsnap >/dev/null 2>&1 || { echo "swcsnap missing" >&2; exit 1; }
swcsnap image "$TMP" || exit 1
magick "$TMP" "$OUT" || cp "$TMP" "$OUT"
rm -f "$TMP"
SH
    chmod 755 "$TARGET$_h/bin/fullscreenshot.sh"
    # power menu (rofi + loginctl, works with elogind under dinit)
    [ "$ROFI" = yes ] && extra_file "scripts/powermenu" "$_h/.local/bin/powermenu"
    [ "$CHUM" = yes ] && extra_file "scripts/selectscreenshot.sh" "$_h/bin/selectscreenshot.sh"

    tchroot "chown -R '$USER_NAME' '$_h'" 2>/dev/null || true
    info "extras installed"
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
    if have curl && curl -fsSL --max-time 20 -o "$TARGET$_dst" "$EXTRAS_URL/$_rel" 2>/dev/null; then
        chmod 755 "$TARGET$_dst"
        info "extras: $_rel (downloaded)"
        return 0
    fi
    warn "could not install extras/$_rel: no local copy and $EXTRAS_URL is unreachable"
    return 1
}

write_cports_templates() {
    # cbuild refuses to run as root and needs bwrap, so building packages on the
    # target is a user job. What the installer can do is leave the templates and
    # a driver script there.
    [ "$CPORTS_TEMPLATES" = yes ] || [ "$DESKTOP_SOURCE" = cports ] || return 0
    _src=$(dirname "$0")/cports
    if [ ! -d "$_src" ]; then
        warn "no cports/ next to the installer; templates not installed"
        return 0
    fi
    msg "Installing cports templates"
    mkdir -p "$TARGET/usr/local/src"
    rm -rf "$TARGET/usr/local/src/chimera-cports"
    cp -R "$_src" "$TARGET/usr/local/src/chimera-cports" ||
        { warn "could not copy cports"; return 0; }
    cat >"$TARGET/usr/local/bin/cports-build" <<'EOCB'
#!/bin/sh
# Build one package from the templates with cbuild.
#
# cbuild is not a package: it is a script inside a cports checkout, so the first
# run clones the official tree, drops our templates into user/ and bootstraps a
# build container. Everything runs as you, never root (cbuild refuses root, and
# the sandbox needs unprivileged user namespaces).
#   cports-build pfetch
set -u
[ "$(id -u)" != 0 ] || { echo "run as your user, not root (use doas only for the apk step)" >&2; exit 1; }
[ -n "${1:-}" ] || { echo "usage: cports-build <package>" >&2; exit 1; }
_pkg=$1

_tpl=/usr/local/src/chimera-cports
[ -d "$_tpl" ] || { echo "no templates in $_tpl (CPORTS_TEMPLATES=no at install time)" >&2; exit 1; }

_root=${CPORTS_ROOT:-$HOME/.cache/cports/tree}
if [ ! -x "$_root/cbuild" ]; then
    echo "==> cloning cports into $_root"
    mkdir -p "$(dirname "$_root")"
    git clone --depth 1 https://github.com/chimera-linux/cports "$_root" || exit 1
fi

# our templates live next to the official ones in user/
for _d in "$_tpl"/*/; do
    [ -f "$_d/template.py" ] || continue
    cp -r "$_d" "$_root/user/"
done

cd "$_root" || exit 1
export CPORTS_ROOT=$_root
export CBUILD_DISTFILES=${CBUILD_DISTFILES:-$HOME/.cache/cports/distfiles}
export CBUILD_PKGDEST=${CBUILD_PKGDEST:-$HOME/.cache/cports/packages}
mkdir -p "$CBUILD_DISTFILES" "$CBUILD_PKGDEST"

command -v apk      >/dev/null 2>&1 || { echo "apk missing: doas apk add base-cbuild-host" >&2; exit 1; }
command -v bwrap    >/dev/null 2>&1 || { echo "bubblewrap missing: doas apk add base-cbuild-host" >&2; exit 1; }
command -v ruff     >/dev/null 2>&1 || command -v flake8 >/dev/null 2>&1 ||
    { echo "cbuild needs a template linter: doas apk add ruff" >&2; exit 1; }

# a signing key is required even for a local build
if [ ! -f etc/config.ini ] || ! grep -q '^key *=' etc/config.ini; then
    echo "==> generating a local signing key"
    ./cbuild keygen || exit 1
fi

# the build container is bootstrapped once
if [ ! -d "${CBUILD_BUILD_ROOT:-$HOME/.cache/cports/root}" ] &&
   [ ! -d build ]; then
    echo "==> bootstrapping the build container (first run only)"
    ./cbuild bootstrap || exit 1
fi

echo "==> building $_pkg"
./cbuild --clean --disable-clean-pkg "user/$_pkg" || exit 1
echo
echo "package written to $CBUILD_PKGDEST; install it with:"
echo "    doas apk add --allow-untrusted $CBUILD_PKGDEST/user/x86_64/$_pkg-*.apk"
EOCB
    chmod 755 "$TARGET/usr/local/bin/cports-build"
    cat >"$TARGET/usr/local/src/chimera-cports/README.local" <<'EOR'
Installed by chimera-install.

The templates here are for cports (the Chimera ports tree). They exist because a
few pieces of this stack are not in the official repositories: bswc, neuwld,
neuswc, neuipc (the compositor), mojito (bar), wawa (wallpaper), hst (terminal),
pfetch and wallust.

Build one of them:

    cports-build bswc
    doas apk add --allow-untrusted ~/.cache/cports/packages/user/x86_64/bswc-*.apk

The first run does the setup for you: it clones the official cports tree into
~/.cache/cports/tree, copies these templates into user/, generates a local
signing key and bootstraps the build container (a few hundred MiB, once). It all
runs as your user -- cbuild refuses to run as root and needs unprivileged user
namespaces.

Requirements, installed with CPORTS_TEMPLATES=yes: base-cbuild-host (apk-tools,
bubblewrap, git, python) and ruff (cbuild requires a template linter).

Override CPORTS_ROOT to use a checkout you already have.

The already-built versions of the compositor stack are available from the
prebuilt overlay (PREBUILT_REPO in the installer), which needs no compiling.
EOR
    tchroot "chown -R '$USER_NAME' /usr/local/src/chimera-cports" 2>/dev/null || true
    info "cports templates in /usr/local/src/chimera-cports (+ /usr/local/bin/cports-build)"
}

install_screenlock() {
    [ "$SCREENLOCK" = yes ] || return 0
    [ "$DESKTOP" = yes ] || return 0
    msg "Building physlock (VT-level lock)"
    # Why not a Wayland locker: swaylock 1.8+ needs ext-session-lock-v1, and
    # 1.7 needs wlr-layer-shell *and* wlr-input-inhibitor. neuswc has
    # wlr-layer-shell v5 but no input-inhibitor, so 1.7 dies with "failed to
    # inhibit input"; gtklock/waylock/hyprlock need ext-session-lock-v1 too.
    # physlock does not speak Wayland at all: it switches to a free VT and asks
    # for the password through PAM, so no client can draw over it.
    _src=/usr/local/src/physlock
    tchroot "rm -rf $_src && mkdir -p /usr/local/src && git clone --depth 1 https://github.com/muennich/physlock $_src" ||
        { warn "could not clone physlock"; return 0; }
    # physlock ships a plain Makefile; Chimera's make is bmake, with GNU make
    # available only if installed, so try both
    # HAVE_SYSTEMD=0 HAVE_ELOGIND=1 is what makes it link here: the Makefile
    # defaults to -lsystemd, and Chimera has no libsystemd (elogind provides
    # the same sd-login API as -lelogind)
    tchroot "cd $_src && bmake CC=clang HAVE_SYSTEMD=0 HAVE_ELOGIND=1 &&
             bmake install PREFIX=/usr/local" ||
        { warn "physlock build failed (needs bmake, clang, linux-pam-devel, elogind-devel, linux-headers)"; return 0; }
    tchroot "chmod u+s /usr/local/bin/physlock" || warn "could not set the setuid bit on physlock"
    # Chimera keeps PAM services in /usr/lib/pam.d and has no /etc/pam.d at
    # all, so writing to the FHS path fails silently
    _pam=$TARGET/usr/lib/pam.d
    [ -d "$TARGET/etc/pam.d" ] && _pam=$TARGET/etc/pam.d
    mkdir -p "$_pam"
    cat >"$_pam/physlock" <<'PAM'
# written by chimera-install
auth       include      system-login
account    include      system-login
password   include      system-login
session    include      system-login
PAM
    info "physlock installed (super+l); -d detaches, useful in suspend hooks"
}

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
    for _wu in "$WALLPAPER_URL" "$ROFI_IMAGE_URL"; do
        [ -n "$_wu" ] || continue
        if have curl && curl -fsSL -A 'Mozilla/5.0 (X11; Linux x86_64)' \
                --max-time 120 -o "$TARGET$WALLPAPER_FILE" "$_wu"; then
            _wgot=yes
            break
        fi
        # Chimera's fetch has no -H: it takes --user-agent=, and the -H form
        # fails with "parse error" (which is how the wallpaper never arrived and
        # the desktop booted black)
        if have fetch && fetch -q -o "$TARGET$WALLPAPER_FILE" \
                --user-agent='Mozilla/5.0 (X11; Linux x86_64)' "$_wu" 2>/dev/null; then
            _wgot=yes
            break
        fi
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
    # The config goes to the user's ~/.config: bswc looks in
    #   $XDG_CONFIG_HOME/bswc/bswc.conf, then ~/.config/bswc/bswc.conf,
    #   then /etc/bswc/bswc.conf
    # first match wins and there is no merge, so the per-user file is the right
    # default: editable without root, and it shadows anything system-wide.
    _home=""
    if [ -n "$USER_NAME" ]; then
        _home=$(tchroot_out "eval echo ~$USER_NAME" | tr -d '\r')
    fi
    [ -n "$_home" ] || _home=/root
    _user=${USER_NAME:-root}


    # xdg-desktop-portal picks its implementation from portals.conf. Luciole
    # ships a FileChooser backend (share/xdg-desktop-portal/portals/luciole.portal);
    # without this file the desktop has no configuration at all and every
    # GTK/picker request lands nowhere. GTK stays as default so screenshots and
    # the rest keep whatever the desktop provides.
    if [ "$FILEMANAGER" = luciole ]; then
        _pconf="$_home/.config/xdg-desktop-portal/portals.conf"
        mkdir -p "$TARGET$(dirname "$_pconf")"
        cat >"$TARGET$_pconf" <<'PORTALCONF'
[preferred]
default=gtk
org.freedesktop.impl.portal.FileChooser=luciole;gtk
PORTALCONF
        _uid=$(tchroot_out "id -u $_user" | tr -d '\r')
        [ -n "$_uid" ] && chown "$_uid" "$TARGET$_pconf" 2>/dev/null || :
        info "file picker: luciole (portal), gtk fallback"
    fi

    _conf="$_home/.config/bswc/bswc.conf"
    mkdir -p "$TARGET$(dirname "$_conf")"
    if [ -f "$TARGET/usr/local/src/bswc/src/bswc.conf.example" ]; then
        cp "$TARGET/usr/local/src/bswc/src/bswc.conf.example" "$TARGET$_conf"
        # bswc refuses to start without a config file, and the example shipped
        # upstream does not parse: the parser rejects inline comments
        # ("invalid value for '5 # max of 10' for 'workspaces'")
        sed_inplace "$TARGET$_conf" -e 's/[[:space:]]*#.*$//' -e '/^$/d'
    else
        # prebuilt packages: no source tree to copy the example from, so write
        # the base settings by hand (the binds are appended below in both cases)
        cat >"$TARGET$_conf" <<'BASECONF'
set motion_throttle_hz 85
set border_col_active 0x060a07
set border_col_normal 0xe6e1dc
set border_width 4
set master_width 60
set gaps 50
set workspaces 5
BASECONF
    fi
        # keybinds mirror the river config from the reference dotfiles: Super is
        # the modifier, Super+t terminal, Super+a launcher, Super+p area
        # screenshot, Super+e file manager, Super+Ctrl arrows focus, Super+Shift
        # arrows resize, Super+1..5 workspaces, Super+click move/resize/float.
        # Actions bswc does not have (zoom, absolute move, fullscreen) are left
        # out on purpose instead of mapped to something else.
        sed_inplace "$TARGET$_conf" -e 's/[[:space:]]*#.*$//' -e '/^$/d' -e '/^bind /d'
        {
            printf '\n# written by chimera-install (Super = logo, like river)\n'
            printf 'bind key t         logo        spawn footclient\n'
            if tchroot "command -v rofi >/dev/null 2>&1"; then
                # with the picker enabled the emoji mode has to come from the
                # command line: rofi ignores "name:command" inside modes: and
                # then fails to start at all
                if [ "$ROFI_EMOJI" = yes ]; then
                    # spawn is execvp, not a shell: quotes would be passed
                    # through literally and rofi would try to run a path that
                    # ends in a quote character
                    printf 'bind key a         logo        spawn rofi -modi emoji:%s/.local/bin/rofi-emoji -show drun\n' "$_home"
                else
                    printf 'bind key a         logo        spawn rofi -show drun\n'
                fi
                printf 'bind key v         logo        spawn rofi -show run\n'
            else
                printf '# bind key a        logo        spawn rofi -show drun\n'
            fi
            if tchroot "command -v luciole >/dev/null 2>&1"; then
                printf 'bind key e         logo        spawn luciole\n'
            elif tchroot "command -v thunar >/dev/null 2>&1"; then
                printf 'bind key e         logo        spawn thunar\n'
            else
                printf '# bind key e        logo        spawn luciole\n'
            fi
            if tchroot "command -v chum >/dev/null 2>&1"; then
                printf 'bind key p         logo        spawn %s/bin/selectscreenshot.sh\n' "$_home"
            else
                printf '# bind key p        logo        spawn ~/bin/selectscreenshot.sh\n'
            fi
            if tchroot "command -v swcsnap >/dev/null 2>&1"; then
                printf 'bind key Print     none        spawn %s/bin/fullscreenshot.sh\n' "$_home"
            fi
            if [ "$BROWSER" = librewolf ]; then
                printf 'bind key f         logo        spawn librewolf\n'
            else
                printf '# bind key f         logo        spawn librewolf   # BROWSER=none\n'
            fi
            if [ "$SCREENLOCK" = yes ]; then
                printf 'bind key l         logo        spawn /usr/local/bin/physlock -d\n'
            else
                printf '# bind key l         logo        spawn physlock -d   # SCREENLOCK=no\n'
            fi
            if tchroot "command -v rofi >/dev/null 2>&1"; then
                printf 'bind key BackSpace logo        spawn %s/.local/bin/powermenu\n' "$_home"
            else
                printf '# bind key BackSpace logo        spawn ~/.local/bin/powermenu\n'
            fi
            printf '\n'
            printf 'bind key q         logo        kill_sel\n'
            printf 'bind key q         shift,logo  quit\n'
            printf 'bind key w         logo        toggle_float\n'
            printf 'bind key Right     logo,ctrl   focus_next\n'
            printf 'bind key Left      logo,ctrl   focus_prev\n'
            printf 'bind key k         shift,logo  master_next\n'
            printf 'bind key j         shift,logo  master_prev\n'
            printf 'bind key Right     shift,logo  master_resize  50\n'
            printf 'bind key Left      shift,logo  master_resize -50\n'
            printf '\nbind button left   logo mouse_move\nbind button right  logo mouse_resize\nbind button middle logo toggle_float\n\n'
            for _w in 1 2 3 4 5; do
                printf 'bind key %s         logo        workspace_goto %s\n' "$_w" "$_w"
                printf 'bind key %s         shift,logo  workspace_moveto %s\n' "$_w" "$_w"
            done
        } >>"$TARGET$_conf"
        chmod 644 "$TARGET$_conf"
        info "bswc config: $_conf (user $_user)"

    mkdir -p "$TARGET$_home"
    cat >"$TARGET$_home/start-bswc.sh" <<'EOS'
#!/bin/sh
# Start bswc on the current tty.
#
# swc talks to swc-launch (setuid root), which opens the DRM device and the
# input devices and does the VT switching, so the user does not need the
# video/render/input groups.
: "${XDG_RUNTIME_DIR:=/run/user/$(id -u)}"
export XDG_RUNTIME_DIR
[ -d "$XDG_RUNTIME_DIR" ] || {
    # only elogind creates /run/user/<uid>; without it, fall back to a private
    # directory (swc-launch would do this itself, but then the socket path is
    # unpredictable for the clients started below)
    XDG_RUNTIME_DIR=/tmp/xdg-$(id -u)
    export XDG_RUNTIME_DIR
    mkdir -p "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
}
export XKB_DEFAULT_LAYOUT=${XKB_DEFAULT_LAYOUT:-us}
export TERMINAL=foot
export MOZ_ENABLE_WAYLAND=1

_log="$XDG_RUNTIME_DIR/bswc.log"

# bswc refuses to start without a DRM render node, and a failure here used to
# end the session (and loop); report it and stay put instead
if ! ls /dev/dri/renderD* >/dev/null 2>&1; then
    echo "no /dev/dri/renderD*: bswc needs a DRM render node."
    echo "A VM with plain virtio-gpu has none -- bswc cannot run there (luwm/wld can)."
    echo "On bare metal check that amdgpu loaded: dmesg | grep -i amdgpu"
    exit 0
fi

# a lean system has no syslog-ng, so /dev/log may not exist; keep a file
if [ -S /dev/log ] && command -v logger >/dev/null 2>&1; then
    swc-launch bswc 2>&1 | tee -a "$_log" | logger -t bswc &
else
    swc-launch bswc >"$_log" 2>&1 &
fi

# A killed compositor leaves wayland-0 and wayland-0.lock behind. bswc then
# starts on wayland-1 while this script watches wayland-0 -- it sees the stale
# socket, decides everything is up, and the clients below all connect to a dead
# path, which looks exactly like "nothing loaded". Clear the leftovers when no
# compositor is running, and then look for whatever socket actually appears.
if ! pgrep -x bswc >/dev/null 2>&1; then
    rm -f "$XDG_RUNTIME_DIR"/wayland-* 2>/dev/null || true
fi

# wait for the compositor socket instead of guessing with sleep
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
    echo "bswc did not come up; last lines of $_log:"
    echo "-------------------------------------------------------------"
    tail -n 25 "$_log" 2>/dev/null
    echo "-------------------------------------------------------------"
    echo "swc-launch needs the setuid helper: ls -l $(command -v swc-launch)"
    echo "run ~/start-bswc.sh once the cause is fixed; 'exit' returns to the prompt"
    exit 0
fi

# everything below is a wayland client: use the socket that appeared, which is
# not necessarily wayland-0 after a restart
export WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-$(basename "$_sock")}

# everything that is a wayland *client* lives in ~/.config/bswc/autostart.sh:
# this file only owns the compositor, and the installer rewrites it on the next
# install while the hook survives. Run it in the background so a blocking command
# in there cannot keep the compositor from being waited on.
if [ -x "$HOME/.config/bswc/autostart.sh" ]; then
    "$HOME/.config/bswc/autostart.sh" >/tmp/autostart.log 2>&1 &
fi

wait
EOS
    chmod 755 "$TARGET$_home/start-bswc.sh"
    tchroot "chown -R '$USER_NAME' '$_home'" 2>/dev/null || true
    info "launcher written to $_home/start-bswc.sh"

    # the user-editable half: a separate file so it survives a launcher rewrite
    # and can hold anything session-scoped
    mkdir -p "$TARGET$_home/.config/bswc"
    cat >"$TARGET$_home/.config/bswc/autostart.sh" <<'EOAS'
#!/bin/sh
# autostart.sh -- what starts together with the compositor.
#
# Called by ~/start-bswc.sh once the wayland socket exists, with XDG_RUNTIME_DIR
# and WAYLAND_DISPLAY already exported. Anything added here runs inside the
# session and dies with it.
#
# Resolution: wlr-randr does NOT work on bswc. libswc implements no
# zwlr_output_manager_v1 and always takes the connector's preferred mode, so the
# mode has to come from the kernel cmdline instead (KERNEL_EXTRA in the answer
# file, or edit the cmdline and rebuild the UKI):
#   video=HDMI-A-1:1920x1080@60

# foot server and one terminal on the first workspace. The server has to come
# first: footclient hands the window over and exits, and retrying is cheap until
# its socket exists.
if command -v foot >/dev/null 2>&1; then
    foot --server >/dev/null 2>&1 &
fi
if command -v footclient >/dev/null 2>&1; then
    _i=0
    while [ "$_i" -lt 25 ]; do
        footclient >/dev/null 2>&1 && break
        _i=$((_i + 1))
        sleep 0.2
    done
fi

# notifications: mako draws with layer-shell, so it needs the compositor up
command -v mako >/dev/null 2>&1 && mako >/tmp/mako.log 2>&1 &

# wallpaper (wawa, the native tool of this stack)
[ -f /usr/share/backgrounds/bacher-erloest.jpg ] &&
    wawa stretch /usr/share/backgrounds/bacher-erloest.jpg &

# the bar: bar.sh feeds mojito (lemonbar-compatible)
[ -x "$HOME/bin/bar.sh" ] && "$HOME/bin/bar.sh" >/tmp/bar.log 2>&1 &

# anything else, e.g.
#bswcctl ...
EOAS
    chmod 755 "$TARGET$_home/.config/bswc/autostart.sh"
    tchroot "chown '$USER_NAME' '$_home/.config/bswc/autostart.sh'" 2>/dev/null || true
    info "autostart hook written to $_home/.config/bswc/autostart.sh"

    # audio keeps the distribution default: pipewire, wireplumber and
    # pipewire-pulse are started by their user services at login. ~/bin/audio is
    # only a switch, so the stack can be turned off without editing units.
    mkdir -p "$TARGET$_home/bin"
    cat >"$TARGET$_home/bin/audio" <<'EOA'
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
    chmod 755 "$TARGET$_home/bin/audio"



    tchroot "chown -R '$USER_NAME' '$_home/bin' '$_home/start-bswc.sh'" 2>/dev/null || true
    info "wayland stack ready"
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
    - for bswc, log in on a tty and run ~/start-bswc.sh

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
cleanup() {
    _rc=$?
    [ "$_clean_exit" = 1 ] && return 0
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
        for _v in DESKTOP DESKTOP_SOURCE FILEMANAGER PREBUILT_REPO INITRAMFS \
                  BOOT_FALLBACK BOOTLOADER SECUREBOOT TWO_PHASE DROP_INITRAMFS_TOOLS; do
            eval "printf '%s=%s\n' \"$_v\" \"\${$_v}\""
        done
        echo
        echo "# what is actually installed"
        for _p in bswc neuswc neuwld luciole thunar xdg-desktop-portal \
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
    : >"$LOG"
    chmod 600 "$LOG"
    log "chimera-install $VERSION started $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
    trap cleanup EXIT INT TERM HUP

    check_only=0
    while getopts "a:yl:t:ch" opt; do
        case $opt in
            a) ANSWERS=$OPTARG ;;
            y) YES=1 ;;
            l) LOG=$OPTARG ;;
            t) TARGET=$OPTARG ;;
            c) check_only=1 ;;
            h) usage; exit 0 ;;
            *) usage; exit 1 ;;
        esac
    done

    preflight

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
        exit 0
    fi

    [ -n "$ANSWERS" ] && load_answers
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

    install_wayland_impl
    install_shell_extras
    install_wallust
    setup_autologin
    install_wallpaper
    install_screenlock
    install_fastfetch
    write_cports_templates
    install_kernel_refresh
    # keys must exist before install_bootloader signs the images; enrollment
    # happens later, inside sign_efi_files (single phase) or phase 2
    sbctl_ensure_keys
    install_bootloader
    [ "$TWO_PHASE" = yes ] && write_finish_script
    # the stack goes first: extras build against wld.pc/swc.pc and the protocol
    # headers that install_wayland_stack installs, so the old order made
    # mojito/chum/hst/swiv fail to compile
    install_wayland_stack
    install_extras
    write_install_summary
    finalize
}

main "$@"
