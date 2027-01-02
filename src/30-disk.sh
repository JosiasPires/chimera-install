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

