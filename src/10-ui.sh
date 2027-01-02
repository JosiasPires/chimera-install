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

