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

