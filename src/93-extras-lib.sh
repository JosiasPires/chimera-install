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

