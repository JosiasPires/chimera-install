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
