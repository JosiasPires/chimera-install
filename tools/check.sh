#!/bin/sh
# Static checks for every script in the repository.
#
# The installer is POSIX sh: it runs under the target's /bin/sh, which is not
# bash (no arrays, no local, no ${x:1}, no [[ ]]). Syntax is checked with sh and,
# when present, with dash -- the closest thing to that /bin/sh. mksh is not part
# of the target and is not used here. shellcheck runs when available (it is not
# in Chimera's repositories, so it usually is not).
#
# Every bug found in this project so far would have been caught by "does it
# even parse" plus a shellcheck pass on quoting and set -u.
set -u
cd "$(dirname "$0")/.." || exit 1

_rc=0
_n=0
_notes=""
for _f in $(git ls-files '*.sh' 2>/dev/null || ls *.sh extras/**/*.sh tools/*.sh); do
    [ -f "$_f" ] || continue
    _n=$((_n + 1))
    if ! sh -n "$_f" 2>/tmp/sh-n.err; then
        echo "sh -n FAILED: $_f"
        cat /tmp/sh-n.err
        _rc=1
    fi
    # sh on the development host is bash, which parses bashisms happily; dash
    # is the strict pass that catches what the target's /bin/sh would reject
    if command -v dash >/dev/null 2>&1; then
        if ! dash -n "$_f" 2>/tmp/dash-n.err; then
            echo "dash -n FAILED: $_f"
            cat /tmp/dash-n.err
            _rc=1
        fi
    fi
    if command -v shellcheck >/dev/null 2>&1; then
        # advisory only: the installer is developed where shellcheck is not
        # packaged, so a finding here is something to read, not a gate -- a gate
        # would make the check fail only on machines that happen to have it
        _sc=$(shellcheck -s sh -e SC2086,SC1090,SC1091,SC3045,SC3054,SC2016 \
            -f gcc "$_f" 2>&1 | grep -c ':')
        [ "$_sc" = 0 ] || _notes="$_notes $_f:$_sc"
    fi
done

# the installer must never put a password in argv again
if grep -n 'openssl passwd -6 -salt "[^"]*" "\$' chimera-install.sh >/dev/null 2>&1; then
    echo "FAILED: password passed as an argument to openssl passwd (visible in ps)"
    _rc=1
fi

# GNU-ism guard: Chimera's sed is BSD
# (comments are skipped: the file documents the pitfall in prose)
if awk '/sed -i [^-]/ && $0 !~ /^[[:space:]]*#/ {print NR": "$0; found=1}
        END{exit !found}' chimera-install.sh; then
    echo "FAILED: bare 'sed -i' -- Chimera ships BSD sed, use sed_inplace"
    _rc=1
fi

# The installer is edited programmatically, and a botched slice once duplicated
# the whole tail of the file -- main() ended up being called twice, so the
# install ran twice. (A duplicate-function check is not usable here: die, msg
# and sed_inplace are legitimately redefined inside the finish-script heredoc.)
_maincalls=$(grep -c '^main "\$@"' chimera-install.sh)
if [ "$_maincalls" != 1 ]; then
    echo "FAILED: the main \"\$@\" call appears $_maincalls times (expected exactly 1)"
    _rc=1
fi
if ! grep -q '^main "$@"' chimera-install.sh; then
    echo "FAILED: the script never calls main"
    _rc=1
fi

# Every project function that main() calls must exist. A refactor once left
# "install_wayland_stack" in the install flow after the function was deleted;
# the script parses, installs everything else happily, and the compositor is
# simply never installed -- no error until a user sees a black screen.
if ! awk '
    FNR == NR { if (/^[a-z][a-z0-9_]*\(\)/) { n = $0; sub(/\(\).*/, "", n); defined[n] = 1 } next }
    /^[[:space:]]+(install|setup|write|finish|sign|sbctl|finalize)[a-z0-9_]*[[:space:]]*$/ {
        name = $1
        if (!(name in defined)) { printf "line %d: %s is called but never defined\n", FNR, name; bad = 1 }
    }
    END { exit bad }
' chimera-install.sh chimera-install.sh; then
    echo "FAILED: a function is called in the install flow but is not defined"
    _rc=1
fi

# Underscore-prefixed names are the project's temporaries (_h, _pk, _w).
# Under set -u, using one that nothing assigned aborts the install halfway --
# exactly how a $_home that only the deleted install_wallust ever set killed a
# run right after the compositor had installed successfully.
if ! awk '
    FNR == NR {
        l = $0
        gsub(/[;\t()]/, " ", l)
        while (match(l, /(^| )_[A-Za-z0-9_]+=/)) {
            v = substr(l, RSTART, RLENGTH); sub(/^ /, "", v); sub(/=.*/, "", v); set[v] = 1
            l = substr(l, RSTART + RLENGTH)
        }
        if ($0 ~ /(^|[[:space:]])read[[:space:]]/) {
            n = split($0, a, /[[:space:]]+/)
            for (k = 1; k <= n; k++) { t = a[k]; gsub(/[^A-Za-z0-9_]/, "", t); if (t ~ /^_[A-Za-z0-9_]+$/) set[t] = 1 }
        }
        l2 = $0
        while (match(l2, /for[[:space:]]+_[A-Za-z0-9_]+[[:space:]]+in/)) {
            v = substr(l2, RSTART, RLENGTH); sub(/^for[[:space:]]+/, "", v); sub(/[[:space:]]+in$/, "", v); set[v] = 1
            l2 = substr(l2, RSTART + RLENGTH)
        }
        if ($0 ~ /^[[:space:]]*ask[[:space:]]+_[A-Za-z0-9_]+/) { v = $2; set[v] = 1 }
        next
    }
    {
        line = $0
        while (match(line, /\$_[A-Za-z0-9_]+/)) {
            name = substr(line, RSTART + 1, RLENGTH - 1)
            if (!(name in set) && !(name in seen)) { printf "line %d: %s is used but never assigned\n", FNR, name; seen[name] = 1; bad = 1 }
            line = substr(line, RSTART + RLENGTH)
        }
    }
    END { exit bad }
' chimera-install.sh chimera-install.sh; then
    echo "FAILED: a temporary variable is used but never assigned (set -u aborts there)"
    _rc=1
fi

# The overlay moved from the "user" category to "extra". A path that still says
# apk/user does not fail loudly: apk just cannot reach it and everything falls
# back to --allow-untrusted, so the install looks fine and every package is
# unsigned.
if grep -n 'apk/user' chimera-install.sh | grep -v '^\s*[0-9]*:\s*#' >/dev/null 2>&1; then
    echo "FAILED: the installer still points at apk/user; the category is extra"
    grep -n 'apk/user' chimera-install.sh | head -3
    _rc=1
fi

[ -z "$_notes" ] || echo "shellcheck (advisory):$_notes"
echo "checked $_n script(s)"
[ "$_rc" = 0 ] && echo "OK" || echo "FAILURES"
exit $_rc
