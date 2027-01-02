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
