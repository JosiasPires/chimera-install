#!/bin/sh
# Behavioural tests for chimera-install.sh:
#
#   1. prebuilt key pinning: a key matching PREBUILT_KEY_SHA256 is accepted and
#      copied into the target; a mismatch, a fetch failure or a malformed hash
#      aborts; install_wayland_stack_prebuilt never retries untrusted
#   2. autologin only with FDE=yes, in setup_autologin and in the .bash_profile
#      written by install_shell_extras
#   3. traps: cleanup runs once from EXIT, INT exits 130, TERM/HUP exit 143
#
# The installer is sourced with its final 'main "$@"' line removed, so the real
# functions run against stubbed system tools. No disk, chroot or network is
# touched.
set -u
cd "$(dirname "$0")/.." || exit 1

_tmp=$(mktemp -d) || exit 1
trap 'rm -rf "$_tmp"' EXIT
sed '/^main "\$@"$/d' chimera-install.sh >"$_tmp/lib.sh" || exit 1

_fail=0
_pass=0
ok() { _pass=$((_pass + 1)); printf 'ok: %s\n' "$1"; }
bad() { _fail=$((_fail + 1)); printf 'FAIL: %s\n' "$1"; }

# --- 1. prebuilt key pinning ------------------------------------------------
printf 'TEST-KEY' >"$_tmp/good.pub"
_goodhash=$(openssl dgst -sha256 "$_tmp/good.pub" 2>/dev/null | awk '{print $NF}')
[ -n "$_goodhash" ] || _goodhash=$(sha256sum "$_tmp/good.pub" | awk '{print $1}')
_badhash=$(printf '0%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 63 64)

# fake curl: with -o writes $FAKE_KEY to the output file (or fails with
# $FAKE_FAIL); without -o prints the NAME file
_fake_curl() {
    _out=""
    while [ "$#" -gt 0 ]; do
        case $1 in
            -o) _out=$2; shift 2 ;;
            --max-time) shift 2 ;;
            -*) shift ;;
            *) shift ;;
        esac
    done
    if [ -n "$_out" ]; then
        [ -z "${FAKE_FAIL:-}" ] || return 1
        printf '%s' "$FAKE_KEY" >"$_out"
        return 0
    fi
    printf '%s\n' "${FAKE_NAME:-ci.rsa.pub}"
}

# 1a. matching key: verified, stored, trusted
if (
    . "$_tmp/lib.sh"
    mkdir -p "$_tmp/t1"
    TMPDIR="$_tmp/t1"
    PREBUILT_REPO="https://example.invalid/apk/extra/x86_64"
    PREBUILT_KEY=""
    PREBUILT_KEY_SHA256="$_goodhash"
    FAKE_KEY="TEST-KEY"
    have() { [ "$1" = curl ]; }
    curl() { _fake_curl "$@"; }
    prebuilt_check_key >/dev/null 2>&1 &&
        [ "$_PB_KEY_DONE" = yes ] &&
        [ "$_PB_TRUST" = "" ] &&
        [ "$_PB_KEY_NAME" = ci.rsa.pub ] &&
        [ -s "$_PB_KEY_FILE" ] &&
        [ "$(cat "$_PB_KEY_FILE")" = "TEST-KEY" ]
); then
    ok "matching key is verified and stored"
else
    bad "matching key is verified and stored"
fi

# 1b. mismatching key: aborts before anything is done
_out=$(
    . "$_tmp/lib.sh"
    mkdir -p "$_tmp/t2"
    TMPDIR="$_tmp/t2"
    PREBUILT_REPO="https://example.invalid/apk/extra/x86_64"
    PREBUILT_KEY=""
    PREBUILT_KEY_SHA256="$_badhash"
    FAKE_KEY="TEST-KEY"
    have() { [ "$1" = curl ]; }
    curl() { _fake_curl "$@"; }
    prebuilt_check_key 2>&1
)
_rc=$?
case "$_rc:$_out" in
    *"refusing to touch the disk"*)
        [ "$_rc" != 0 ] && ok "mismatching key aborts with the disk intact" ||
            bad "mismatching key aborts with the disk intact" ;;
    *) bad "mismatching key aborts with the disk intact" ;;
esac

# 1c. key that cannot be fetched: aborts instead of installing untrusted
_out=$(
    . "$_tmp/lib.sh"
    mkdir -p "$_tmp/t3"
    TMPDIR="$_tmp/t3"
    PREBUILT_REPO="https://example.invalid/apk/extra/x86_64"
    PREBUILT_KEY=""
    PREBUILT_KEY_SHA256="$_goodhash"
    FAKE_FAIL=1
    FAKE_KEY="TEST-KEY"
    have() { [ "$1" = curl ]; }
    curl() { _fake_curl "$@"; }
    prebuilt_check_key 2>&1
)
_rc=$?
case "$_rc:$_out" in
    *"could not fetch the repository key"*)
        [ "$_rc" != 0 ] && ok "unreachable key aborts" || bad "unreachable key aborts" ;;
    *) bad "unreachable key aborts" ;;
esac

# 1d. empty/malformed pinned hash: refuses to run
_out=$(
    . "$_tmp/lib.sh"
    PREBUILT_REPO="https://example.invalid/apk/extra/x86_64"
    PREBUILT_KEY_SHA256=""
    prebuilt_check_key 2>&1
)
_rc=$?
case "$_rc:$_out" in
    *"PREBUILT_KEY_SHA256 must be"*)
        [ "$_rc" != 0 ] && ok "empty pinned hash is refused" || bad "empty pinned hash is refused" ;;
    *) bad "empty pinned hash is refused" ;;
esac

# 1e. key name with a path separator: refused before touching /usr/lib/apk/keys
_out=$(
    . "$_tmp/lib.sh"
    mkdir -p "$_tmp/t5"
    TMPDIR="$_tmp/t5"
    PREBUILT_REPO="https://example.invalid/apk/extra/x86_64"
    PREBUILT_KEY_SHA256="$_goodhash"
    FAKE_NAME="../../etc/passwd"
    have() { [ "$1" = curl ]; }
    curl() { _fake_curl "$@"; }
    prebuilt_check_key 2>&1
)
_rc=$?
case "$_rc:$_out" in
    *"invalid repository key name"*)
        [ "$_rc" != 0 ] && ok "key name with '/' is refused" || bad "key name with '/' is refused" ;;
    *) bad "key name with '/' is refused" ;;
esac

# 1f. prebuilt_install_key copies the verified key into the target
if (
    . "$_tmp/lib.sh"
    mkdir -p "$_tmp/t6" "$_tmp/target1"
    TMPDIR="$_tmp/t6"
    TARGET="$_tmp/target1"
    PREBUILT_REPO="https://example.invalid/apk/extra/x86_64"
    PREBUILT_KEY=""
    PREBUILT_KEY_SHA256="$_goodhash"
    FAKE_KEY="TEST-KEY"
    have() { [ "$1" = curl ]; }
    curl() { _fake_curl "$@"; }
    tchroot() { mkdir -p "$TARGET/usr/lib/apk/keys"; }
    prebuilt_check_key >/dev/null 2>&1 &&
        prebuilt_install_key >/dev/null 2>&1 &&
        [ -f "$TARGET/usr/lib/apk/keys/ci.rsa.pub" ] &&
        [ "$(cat "$TARGET/usr/lib/apk/keys/ci.rsa.pub")" = "TEST-KEY" ] &&
        [ "$_PB_TRUST" = "" ] &&
        [ "$_PB_KEY_INSTALLED" = yes ]
); then
    ok "verified key is installed into the target"
else
    bad "verified key is installed into the target"
fi

# 1g. the stack never retries prebuilt_add with --allow-untrusted when the
# signed install fails
: >"$_tmp/calls1"
if (
    . "$_tmp/lib.sh"
    DESKTOP=yes
    FILEMANAGER=none
    ROFI=no
    SCREENSHOT=none
    LOCKER=none
    ROFI_EMOJI=no
    PREBUILT_REPO="https://example.invalid/apk/extra/x86_64"
    prebuilt_install_key() { _PB_TRUST=""; }
    prebuilt_add() { printf '%s\n' "$3" >>"$_tmp/calls1"; return 1; }
    have() { return 1; }
    install_wayland_stack_prebuilt >/dev/null 2>&1
); then
    bad "failed signed install does not retry untrusted (unexpected success)"
else
    if [ "$(wc -l <"$_tmp/calls1" | tr -d ' ')" = 1 ] &&
        [ -z "$(cat "$_tmp/calls1")" ]; then
        ok "failed signed install does not retry untrusted"
    else
        bad "failed signed install does not retry untrusted"
    fi
fi

# 1h. no code path passes --allow-untrusted to apk
if grep -n -- '--allow-untrusted' chimera-install.sh |
    grep -v '^[0-9]*:[[:space:]]*#' >/dev/null 2>&1; then
    bad "chimera-install.sh still contains --allow-untrusted in code"
else
    ok "no --allow-untrusted in chimera-install.sh code"
fi

# --- 2. autologin only with FDE=yes ----------------------------------------
# 2a. FDE=no: setup_autologin writes nothing
if (
    . "$_tmp/lib.sh"
    TARGET="$_tmp/auto1"
    mkdir -p "$TARGET"
    AUTOLOGIN=yes
    FDE=no
    USER_NAME=alucard
    setup_autologin >/dev/null 2>&1 &&
        [ ! -e "$TARGET/etc/dinit.d/agetty" ] &&
        [ ! -d "$TARGET/etc/dinit.d" ]
); then
    ok "setup_autologin does nothing with FDE=no"
else
    bad "setup_autologin does nothing with FDE=no"
fi

# 2b. FDE=yes: agetty autologin and the boot.d link are written
if (
    . "$_tmp/lib.sh"
    TARGET="$_tmp/auto2"
    mkdir -p "$TARGET/etc/dinit.d/boot.d"
    AUTOLOGIN=yes
    FDE=yes
    USER_NAME=alucard
    setup_autologin >/dev/null 2>&1 &&
        grep -q -- '--autologin alucard' "$TARGET/etc/dinit.d/agetty" &&
        [ -L "$TARGET/etc/dinit.d/boot.d/agetty" ] &&
        [ -f "$TARGET/etc/dinit.d/agetty-tty2" ]
); then
    ok "setup_autologin writes agetty with FDE=yes"
else
    bad "setup_autologin writes agetty with FDE=yes"
fi

# 2c. FDE=no: install_shell_extras writes .bashrc but no .bash_profile
if (
    . "$_tmp/lib.sh"
    TARGET="$_tmp/sh1"
    mkdir -p "$TARGET/home/alucard"
    BLE=no
    STARSHIP=no
    USER_NAME=alucard
    AUTOLOGIN=yes
    FDE=no
    tchroot_out() { echo /home/alucard; }
    tchroot() { :; }
    install_shell_extras >/dev/null 2>&1 &&
        [ -f "$TARGET/home/alucard/.bashrc" ] &&
        [ ! -e "$TARGET/home/alucard/.bash_profile" ] &&
        _starship_line=$(grep -n 'starship init bash' "$TARGET/home/alucard/.bashrc" | cut -d: -f1) &&
        _ble_line=$(grep -n '^[[:space:]]*ble-attach' "$TARGET/home/alucard/.bashrc" | cut -d: -f1) &&
        [ -n "$_starship_line" ] && [ -n "$_ble_line" ] && [ "$_starship_line" -lt "$_ble_line" ]
); then
    ok "install_shell_extras skips .bash_profile with FDE=no"
else
    bad "install_shell_extras skips .bash_profile with FDE=no"
fi

# 2d. FDE=yes: .bash_profile starts the compositor on tty1
if (
    . "$_tmp/lib.sh"
    TARGET="$_tmp/sh2"
    mkdir -p "$TARGET/home/alucard"
    BLE=no
    STARSHIP=no
    USER_NAME=alucard
    AUTOLOGIN=yes
    FDE=yes
    tchroot_out() { echo /home/alucard; }
    tchroot() { :; }
    install_shell_extras >/dev/null 2>&1 &&
        grep -q 'start-charawc.sh' "$TARGET/home/alucard/.bash_profile"
); then
    ok "install_shell_extras writes .bash_profile with FDE=yes"
else
    bad "install_shell_extras writes .bash_profile with FDE=yes"
fi

# --- 3. traps: cleanup on EXIT, INT 130, TERM/HUP 143 ----------------------
cat >"$_tmp/trap.sh" <<'TRAP'
#!/bin/sh
# run one scenario with the real cleanup/install_traps from the installer
_action=$1
_lib=$2
_work=$3
. "$_lib"
TARGET="$_work/target"
mkdir -p "$TARGET"
_clean_exit=0
_keyfile="$_work/keyfile"
: >"$_keyfile"
umount_pseudo() { :; }
umount() { :; }
cryptsetup() { :; }
swapoff() { :; }
install_traps
case $_action in
    exit7) exit 7 ;;
    clean) _clean_exit=1; exit 0 ;;
    wait) sleep 30 & _sl=$!; echo "$_sl" >"$_work/sleeppid"; wait "$_sl" ;;
esac
TRAP

# signals ignored at entry cannot be trapped by a non-interactive shell (an
# agent or a CI runner often starts children with SIGINT ignored): reset the
# dispositions before running the harness
_envsig=""
if env --default-signal=INT,TERM,HUP true 2>/dev/null; then
    _envsig="env --default-signal=INT,TERM,HUP"
fi

for _sh in sh dash mksh; do
    command -v "$_sh" >/dev/null 2>&1 || continue

    # plain exit status is preserved and cleanup runs once
    _work="$_tmp/trap-$_sh-exit7"
    mkdir -p "$_work"
    _rc=0
    $_envsig "$_sh" "$_tmp/trap.sh" exit7 "$_tmp/lib.sh" "$_work" 2>"$_work/err" || _rc=$?
    if [ "$_rc" = 7 ] &&
        [ ! -e "$_work/keyfile" ] &&
        [ "$(grep -c 'interrupted, cleaning up' "$_work/err")" = 1 ]; then
        ok "trap/$_sh: exit 7 runs cleanup once and keeps status 7"
    else
        bad "trap/$_sh: exit 7 runs cleanup once and keeps status 7 (rc=$_rc)"
    fi

    # clean exit does not run cleanup
    _work="$_tmp/trap-$_sh-clean"
    mkdir -p "$_work"
    _rc=0
    $_envsig "$_sh" "$_tmp/trap.sh" clean "$_tmp/lib.sh" "$_work" 2>"$_work/err" || _rc=$?
    if [ "$_rc" = 0 ] && [ -e "$_work/keyfile" ] &&
        ! grep -q 'interrupted, cleaning up' "$_work/err"; then
        ok "trap/$_sh: clean exit leaves cleanup alone"
    else
        bad "trap/$_sh: clean exit leaves cleanup alone (rc=$_rc)"
    fi

    # signals: INT -> 130, TERM/HUP -> 143, cleanup once, keyfile removed
    for _sig in INT TERM HUP; do
        case $_sig in
            INT) _want=130 ;;
            *) _want=143 ;;
        esac
        _work="$_tmp/trap-$_sh-$_sig"
        mkdir -p "$_work"
        $_envsig "$_sh" "$_tmp/trap.sh" wait "$_tmp/lib.sh" "$_work" 2>"$_work/err" &
        _pid=$!
        _i=0
        while [ ! -s "$_work/sleeppid" ] && [ "$_i" -lt 100 ]; do
            sleep 0.05
            _i=$((_i + 1))
        done
        kill "-$_sig" "$_pid" 2>/dev/null
        _rc=0
        wait "$_pid" || _rc=$?
        [ -f "$_work/sleeppid" ] && kill "$(cat "$_work/sleeppid")" 2>/dev/null
        if [ "$_rc" = "$_want" ] &&
            [ ! -e "$_work/keyfile" ] &&
            [ "$(grep -c 'interrupted, cleaning up' "$_work/err")" = 1 ]; then
            ok "trap/$_sh: $_sig exits $_want and runs cleanup once"
        else
            bad "trap/$_sh: $_sig exits $_want and runs cleanup once (rc=$_rc)"
        fi
    done
done

# --- XKB defaults derived from the console keymap --------------------------
for _case in "br-abnt2:br:abnt2" "us-intl:us:intl" "uk:gb:" "us:us:" "colemak/en-latin9:us:colemak"; do
    _want_layout=${_case#*:}
    _want_variant=${_want_layout#*:}
    _want_layout=${_want_layout%%:*}
    _case_km=${_case%%:*}
    if (
        . "$_tmp/lib.sh"
        KEYMAP=$_case_km
        set -- $(keymap_xkb_defaults)
        [ "$1" = "$_want_layout" ] && [ "${2:-}" = "$_want_variant" ]
    ); then
        ok "XKB defaults: $_case_km -> $_want_layout ${_want_variant:-<none>}"
    else
        bad "XKB defaults: $_case_km -> $_want_layout ${_want_variant:-<none>}"
    fi
done

# --- XKBVARIANT survives the wizard (ask sets the variable; MENU_RESULT is the
# previous XKB layout menu and used to overwrite the typed variant with "us") --
if ! grep -q '^[[:space:]]*XKBVARIANT=\$MENU_RESULT' chimera-install.sh; then
    ok "XKBVARIANT is not overwritten by the previous menu result"
else
    bad "XKBVARIANT is not overwritten by the previous menu result"
fi

# --- XKB variant validation against xkeyboard-config -----------------------
mkdir -p "$_tmp/xkbroot/usr/share/X11/xkb/symbols"
cat >"$_tmp/xkbroot/usr/share/X11/xkb/symbols/us" <<'XKBUS'
partial alphanumeric_keys
xkb_symbols "basic" {
    name[Group1]= "English (US)";
};
partial alphanumeric_keys
xkb_symbols "colemak" {
    include "us(basic)"
};
XKBUS
if (
    . "$_tmp/lib.sh"
    XKBLAYOUT=us; XKBVARIANT=us
    validate_xkb_target "$_tmp/xkbroot" 2>/dev/null
    [ "$XKBLAYOUT" = us ] && [ -z "$XKBVARIANT" ]
); then
    ok "XKB validate: us/us variant falls back to plain us"
else
    bad "XKB validate: us/us variant falls back to plain us"
fi
if (
    . "$_tmp/lib.sh"
    XKBLAYOUT=us; XKBVARIANT=colemak
    validate_xkb_target "$_tmp/xkbroot" 2>/dev/null
    [ "$XKBLAYOUT" = us ] && [ "$XKBVARIANT" = colemak ]
); then
    ok "XKB validate: us/colemak is preserved"
else
    bad "XKB validate: us/colemak is preserved"
fi
if (
    . "$_tmp/lib.sh"
    XKBLAYOUT=xx; XKBVARIANT=whatever
    validate_xkb_target "$_tmp/xkbroot" 2>/dev/null
    [ "$XKBLAYOUT" = xx ] && [ "$XKBVARIANT" = whatever ]
); then
    ok "XKB validate: missing layout file is left untouched"
else
    bad "XKB validate: missing layout file is left untouched"
fi
if (
    . "$_tmp/lib.sh"
    XKBLAYOUT=us; XKBVARIANT=colemak
    validate_xkb_target "$_tmp/no-xkb-root" 2>/dev/null
    [ "$XKBLAYOUT" = us ] && [ "$XKBVARIANT" = colemak ]
); then
    ok "XKB validate: absent xkeyboard-config keeps layout and variant"
else
    bad "XKB validate: absent xkeyboard-config keeps layout and variant"
fi

# --- optional impala / virt-manager packages -------------------------------
if (
    . "$_tmp/lib.sh"
    IMPALA=yes VIRT_MANAGER=yes
    package_list | grep -q 'impala' &&
        package_list | grep -q 'virt-manager' &&
        package_list | grep -q 'qemu' &&
        package_list | grep -q 'qemu-system-x86_64' &&
        package_list | grep -q 'libvirt'
); then
    ok "IMPALA/VIRT_MANAGER add impala, virt-manager, qemu and libvirt"
else
    bad "IMPALA/VIRT_MANAGER add impala, virt-manager, qemu and libvirt"
fi

# --- optional Bluetooth packages --------------------------------------------
if (
    . "$_tmp/lib.sh"
    DESKTOP=yes BLUETOOTH=yes
    package_list | tr ' ' '\n' | grep -qx bluez &&
        package_list | tr ' ' '\n' | grep -qx bluetui &&
        ! package_list | tr ' ' '\n' | grep -qx bluez-dinit &&
        ! package_list | tr ' ' '\n' | grep -qx pipewire-bluetooth &&
        grep -q 'enable_service bluetoothd' src/50-base.sh
); then
    ok "BLUETOOTH adds bluez and bluetui only (deps pulled by bluez)"
else
    bad "BLUETOOTH adds bluez and bluetui only"
fi
if (
    . "$_tmp/lib.sh"
    BLUETOOTH=no
    ! package_list | tr ' ' '\n' | grep -qx bluez
); then
    ok "BLUETOOTH=no leaves bluez out"
else
    bad "BLUETOOTH=no leaves bluez out"
fi

# --- WIREGUARD=yes installs wg, wg-quick, nftables and openresolv ----------
if (
    . "$_tmp/lib.sh"
    WIREGUARD=yes
    package_list | tr ' ' '\n' | grep -qx wireguard-tools &&
        package_list | tr ' ' '\n' | grep -qx wireguard-tools-wg-quick &&
        package_list | tr ' ' '\n' | grep -qx nftables &&
        package_list | tr ' ' '\n' | grep -qx openresolv
); then
    ok "WIREGUARD=yes installs wireguard-tools, wg-quick, nftables and openresolv"
else
    bad "WIREGUARD=yes installs wireguard-tools, wg-quick, nftables and openresolv"
fi
if (
    . "$_tmp/lib.sh"
    WIREGUARD=no
    ! package_list | tr ' ' '\n' | grep -qx wireguard-tools &&
        ! package_list | tr ' ' '\n' | grep -qx wireguard-tools-wg-quick &&
        ! package_list | tr ' ' '\n' | grep -qx nftables &&
        ! package_list | tr ' ' '\n' | grep -qx openresolv
); then
    ok "WIREGUARD=no leaves WireGuard and nftables out"
else
    bad "WIREGUARD=no leaves WireGuard and nftables out"
fi

# --- extras download fallback via fetch (no curl on the live ISO) -----------
if (
    . "$_tmp/lib.sh"
    TARGET="$_tmp/extra-target"
    mkdir -p "$TARGET"
    EXTRAS_URL="https://example.invalid/extras"
    have() { [ "$1" = fetch ]; }
    curl() { return 1; }
    fetch() {
        _out=""
        while [ "$#" -gt 0 ]; do
            case $1 in
                -o) _out=$2; shift 2 ;;
                -*) shift ;;
                *) shift ;;
            esac
        done
        [ -n "$_out" ] || return 1
        printf '#!/bin/sh\n' >"$_out"
    }
    extra_file scripts/powermenu /.local/bin/powermenu >/dev/null 2>&1 &&
        [ -x "$TARGET/.local/bin/powermenu" ]
); then
    ok "extra_file falls back to fetch when curl/local extras are absent"
else
    bad "extra_file falls back to fetch when curl/local extras are absent"
fi

# --- STDCXX runtime packages (Node/Electron/prebuilt apps) ------------------
if (
    . "$_tmp/lib.sh"
    [ "$STDCXX" = yes ] && STDCXX=yes &&
        package_list | grep -q 'gcc-stdc++-libs' &&
        package_list | grep -q 'libgcc-chimera'
); then
    ok "STDCXX defaults to yes and installs gcc-stdc++-libs + libgcc-chimera"
else
    bad "STDCXX defaults to yes and installs gcc-stdc++-libs + libgcc-chimera"
fi
if (
    . "$_tmp/lib.sh"
    STDCXX=no
    ! package_list | grep -q 'gcc-stdc++-libs' &&
        ! package_list | grep -q 'libgcc-chimera'
); then
    ok "STDCXX=no omits gcc-stdc++-libs and libgcc-chimera"
else
    bad "STDCXX=no omits gcc-stdc++-libs and libgcc-chimera"
fi

# --- MPV option and VA-API mpv.conf ----------------------------------------
if (
    . "$_tmp/lib.sh"
    [ "$MPV" = yes ] && DESKTOP=yes MPV=yes
    package_list | tr ' ' '\n' | grep -qx mpv
); then
    ok "MPV defaults to yes and adds mpv for desktop installs"
else
    bad "MPV defaults to yes and adds mpv for desktop installs"
fi
if (
    . "$_tmp/lib.sh"
    DESKTOP=yes MPV=no
    ! package_list | tr ' ' '\n' | grep -qx mpv
); then
    ok "MPV=no leaves mpv out"
else
    bad "MPV=no leaves mpv out"
fi
if (
    . "$_tmp/lib.sh"
    DESKTOP=no MPV=yes
    ! package_list | tr ' ' '\n' | grep -qx mpv
); then
    ok "MPV is desktop-only (DESKTOP=no leaves mpv out)"
else
    bad "MPV is desktop-only (DESKTOP=no leaves mpv out)"
fi
if (
    . "$_tmp/lib.sh"
    printf 'MPV=no\n' >"$_tmp/mpv.answers"
    ANSWERS="$_tmp/mpv.answers"
    load_answers
    [ "$MPV" = no ]
); then
    ok "MPV is accepted in an answer file"
else
    bad "MPV is accepted in an answer file"
fi
if (
    . "$_tmp/lib.sh"
    TARGET="$_tmp/mpvtarget"
    rm -rf "$TARGET"
    mkdir -p "$TARGET"
    USER_NAME=alucard
    tchroot() { :; }
    write_mpv_config /home/alucard &&
        grep -qx 'vo=gpu' "$TARGET/home/alucard/.config/mpv/mpv.conf" &&
        grep -qx 'hwdec=vaapi' "$TARGET/home/alucard/.config/mpv/mpv.conf"
); then
    ok "MPV writes ~/.config/mpv/mpv.conf with vo=gpu and hwdec=vaapi"
else
    bad "MPV writes ~/.config/mpv/mpv.conf with vo=gpu and hwdec=vaapi"
fi

# --- htop was a convenience extra, not a dependency ------------------------
if (
    . "$_tmp/lib.sh"
    ! package_list | tr ' ' '\n' | grep -qx htop
); then
    ok "htop is not in the package list"
else
    bad "htop is not in the package list"
fi

# --- clipboard fallback watcher and thin-ring swaylock template -------------
if [ -f extras/scripts/cliphist-menu ] &&
    grep -q 'cliphist' extras/scripts/cliphist-menu &&
    grep -q '"wl-paste", "--type", "text", "--watch", "cliphist", "store"' src/94-desktop.sh &&
    grep -q '"wl-paste", "--type", "image", "--watch", "cliphist", "store"' src/94-desktop.sh; then
    ok "clipboard watchers are installed by the session config"
else
    bad "clipboard watcher is installed by the session config"
fi
if grep -q 'inside-color={{ background }}00' src/95-wallust.sh &&
    grep -q 'show-keyboard-layout' src/95-wallust.sh &&
    grep -q 'layout-text-color={{ foreground }}' src/95-wallust.sh &&
    grep -q 'ring-color={{ color3' src/95-wallust.sh &&
    grep -q 'primary = "{{ color3' src/95-wallust.sh &&
    ! grep -q 'image={{ wallpaper }}' src/95-wallust.sh; then
    ok "swaylock template uses thin warm ring and keeps the keyboard layout"
else
    bad "swaylock template uses thin ring and keeps the keyboard layout"
fi
if grep -q 'wl-copy --type image/png' src/92-extras.sh &&
    grep -q 'grim slurp wl-clipboard' src/80-prebuilt.sh; then
    ok "screenshots are saved and copied to the clipboard"
else
    bad "screenshots are saved and copied to the clipboard"
fi
if grep -q '@import "wallpaper"' src/92-extras.sh &&
    grep -q 'loadfile(arg\[1\])' src/92-extras.sh &&
    grep -q 'loadfile(arg\[1\])' src/95-wallust.sh &&
    grep -q 'exec /usr/bin/rofi' src/92-extras.sh &&
    grep -q 'exec /usr/bin/swaylock' src/95-wallust.sh &&
    ! grep -q 'image=' src/95-wallust.sh; then
    ok "rofi and swaylock backgrounds come from charawc config.lua"
else
    bad "rofi and swaylock backgrounds do not come from config.lua"
fi

printf '%d passed, %d failed\n' "$_pass" "$_fail"
[ "$_fail" -eq 0 ] || exit 1
echo OK
