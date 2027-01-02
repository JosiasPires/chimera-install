#!/bin/sh
# Static checks for every script in the repository.
#
# The installer is POSIX sh: it runs under the target's /bin/sh, which is not
# bash (no arrays, no local, no ${x:1}, no [[ ]]). Syntax is checked with sh and
# with every strict shell that is installed (dash, mksh). mksh matters here even
# though the target does not ship it: it is the pickiest of the three on quoting
# and on here-documents, so it fails on scripts that dash lets through.
# shellcheck runs when available (it is not in Chimera's repositories, so it
# usually is not).
#
# Every bug found in this project so far would have been caught by "does it even
# parse" plus a shellcheck pass on quoting and set -u -- and by the two guards
# below, which exist because parsing is not enough: a call to a function that no
# longer exists parses fine and installs nothing.
set -u
cd "$(dirname "$0")/.." || exit 1

_rc=0
_n=0
_notes=""
_strict=""

if ! sh tools/build-installer.sh --check >/dev/null 2>&1; then
    echo "FAILED: chimera-install.sh is out of date with src/; run tools/build-installer.sh"
    _rc=1
fi

for _shell in dash mksh; do
    command -v "$_shell" >/dev/null 2>&1 && _strict="$_strict $_shell"
done
if [ -z "$_strict" ]; then
    echo "WARNING: neither dash nor mksh is installed: only 'sh -n' runs, and"
    echo "         on this host sh is bash, which accepts every bashism."
    echo "         Install one of them before trusting this check."
fi

# every script that ends up on the target, with or without a .sh name
_scripts=$(git ls-files 2>/dev/null | while IFS= read -r _c; do
    case $_c in
        *.sh) printf '%s\n' "$_c" ;;
        *)
            [ -f "$_c" ] || continue
            # a shebang is only a shebang on line 1 (strip CR for files edited
            # on Windows); binary files have no first line, only noise
            _first=$(head -c 400 "$_c" 2>/dev/null | tr -d '\000' | head -n 1 | tr -d '\r')
            case $_first in
                '#!/bin/sh'|'#!/bin/sh '*) printf '%s\n' "$_c" ;;
                '#!/usr/bin/env sh'|'#!/usr/bin/env sh '*) printf '%s\n' "$_c" ;;
            esac
            ;;
    esac
done)
[ -n "$_scripts" ] || _scripts=$(ls *.sh tools/*.sh extras/scripts/* 2>/dev/null)

while IFS= read -r _f; do
    [ -f "$_f" ] || continue
    _n=$((_n + 1))
    if ! sh -n "$_f" 2>/tmp/sh-n.err; then
        echo "sh -n FAILED: $_f"
        cat /tmp/sh-n.err
        _rc=1
    fi
    # sh on the development host is bash, which parses bashisms happily; these
    # are the strict passes that catch what the target's /bin/sh would reject
    for _sh in $_strict; do
        if ! "$_sh" -n "$_f" 2>/tmp/strict-n.err; then
            echo "$_sh -n FAILED: $_f"
            cat /tmp/strict-n.err
            _rc=1
        fi
    done
    if command -v shellcheck >/dev/null 2>&1; then
        # advisory only: the installer is developed where shellcheck is not
        # packaged, so a finding here is something to read, not a gate -- a gate
        # would make the check fail only on machines that happen to have it
        _sc=$(shellcheck -s sh -e SC2086,SC1090,SC1091,SC3045,SC3054,SC2016 \
            -f gcc "$_f" 2>&1 | grep -c ':' || true)
        [ "$_sc" = 0 ] || _notes="$_notes $_f:$_sc"
    fi
done <<EOF
$_scripts
EOF

# the installer must never put a password in argv again: any form of
# 'openssl passwd' that expands a variable in the same line is visible in ps
if grep -nE 'openssl[[:space:]]+passwd[^#]*\$' chimera-install.sh \
        | grep -v '^[0-9]*:[[:space:]]*#' \
        | grep -v -- '-stdin' >/dev/null 2>&1; then
    echo "FAILED: password passed as an argument to openssl passwd (visible in ps)"
    grep -nE 'openssl[[:space:]]+passwd[^#]*\$' chimera-install.sh | grep -v -- '-stdin' | head -3
    _rc=1
fi

# GNU-ism guard: Chimera's sed is BSD. Any option cluster containing -i counts,
# including 'sed -i -e ...' and 'sed -E -i ...', which the old check missed.
# (comments are skipped: the file documents the pitfall in prose)
if awk '/^[[:space:]]*#/ {next}
         /sed[[:space:]]+(-[^[:space:]]+[[:space:]]+)*-i([^[:alnum:]_]|$)/ {print NR": "$0; found=1}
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
if ! grep -q '^main "\$@"' chimera-install.sh; then
    echo "FAILED: the script never calls main"
    _rc=1
fi

# Every project function that is called must exist. A refactor once left
# "install_wayland_stack" in the install flow after the function was deleted,
# and later the wizard called wipe_disk/partition_disk/mount_target by name: the
# script parses, every step "runs", and the disk is never touched -- no error,
# just an install that does nothing. The old version of this guard only looked at
# bare calls whose name started with install|setup|write|finish|sign|sbctl|
# finalize, so it missed most of main().
#
# Candidates are command-position words that contain an underscore: those are
# either project functions or functions from a package, and external commands
# with an underscore in the name are essentially nonexistent (dashes and dots
# are what real tools use: dbus-update-activation-environment, fsck.fat).
if ! awk '
    FNR == NR {
        # definitions are also nested (add_part is defined inside partition_disk)
        if ($0 ~ /^[[:space:]]*[a-z][a-z0-9_]*\(\)/) { n = $0; sub(/\(.*/, "", n); sub(/^[[:space:]]+/, "", n); defined[n] = 1 }
        next
    }
    {
        line = $0
        # a here-document body is data (lua, rasi, toml, shell for the target),
        # not sh: its keys look exactly like function calls
        if (hd != "") {
            if (line ~ ("^[[:space:]]*" hd "[[:space:]]*$")) hd = ""
            next
        }
        if (match(line, /<<-?['"'"'"]?[A-Za-z_][A-Za-z0-9_]*/)) {
            t = substr(line, RSTART, RLENGTH)
            sub(/^<<-?['"'"'"]?/, "", t)
            hd = t
        }
        # ignore comment lines and keep only the code before a trailing comment
        if (line ~ /^[[:space:]]*#/) next
        sub(/[[:space:]]+#.*/, "", line)
        # split into command positions
        gsub(/&&|\|\||[;|(){]/, "\n", line)
        nseg = split(line, seg, "\n")
        for (i = 1; i <= nseg; i++) {
            s = seg[i]
            sub(/^[[:space:]]+/, "", s)
            sub(/[[:space:]]+$/, "", s)
            sub(/^(then|do|else|elif|if|while|until)[[:space:]]+/, "", s)
            if (s == "") continue
            split(s, w, /[[:space:]]+/)
            c = w[1]
            if (c !~ /^[a-z][a-z0-9_]*$/) continue
            if (c !~ /_/) continue
            if (c in defined) continue
            printf "line %d: %s is called but never defined\n", FNR, c
            bad = 1
        }
    }
    END { exit bad }
' chimera-install.sh chimera-install.sh; then
    echo "FAILED: a function is called but is not defined"
    _rc=1
fi

# Underscore-prefixed names are the project's temporaries (_h, _pk, _w).
# Under set -u, using one that nothing assigned aborts the install halfway --
# exactly how a $_home that only the deleted install_wallust ever set killed a
# run right after the compositor had installed successfully. Both $x and ${x}
# forms count: 23 of the uses in the installer are written ${_x}.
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
        # $x and ${x} in one pass; the trailing expansion (:- - # % +) is not
        # part of the name
        while (match(line, /\$\{?_[A-Za-z0-9_]+/)) {
            name = substr(line, RSTART, RLENGTH)
            sub(/^\$\{?/, "", name)
            if (!(name in set) && !(name in seen)) { printf "line %d: %s is used but never assigned\n", FNR, name; seen[name] = 1; bad = 1 }
            line = substr(line, RSTART + RLENGTH)
        }
    }
    END { exit bad }
' chimera-install.sh chimera-install.sh; then
    echo "FAILED: a temporary variable is used but never assigned (set -u aborts there)"
    _rc=1
fi

# Bashisms that no strict shell accepts, checked by pattern because a syntax
# check is not enough: mksh and dash each accept part of bash's surface (mksh
# takes arrays, dash takes `local`), so "it parses under every shell installed"
# does not mean "it is POSIX". Here-document bodies are skipped: the installer
# legitimately writes a .bashrc for the target, and that one is bash.
#
# The scanner is tolerant on purpose: single- and double-quoted spans are
# blanked before the word tests (so "no local copy" in a message is not a
# finding), character classes like [[:space:]] are blanked too, and a
# here-string (<<<) is recognised before the here-document opener so one can
# never be mistaken for the other. It runs on every script, not just the
# installer -- all of them end up as /bin/sh on the target.
bashism_scan() {
    awk '
    function opens_heredoc(l,   t) {
        if (match(l, /<<-?[ \t]*[\047"\\]?[A-Za-z_][A-Za-z0-9_]*[\047"]?/)) {
            t = substr(l, RSTART, RLENGTH)
            sub(/^<<-?[ \t]*/, "", t)
            gsub(/[\047"\\]/, "", t)
            hd = t
            return 1
        }
        return 0
    }
    {
        line = $0
        if (hd != "") {
            if (line ~ ("^[ \t]*" hd "[ \t]*$")) hd = ""
            next
        }
        if (line ~ /^[ \t]*#/) next
        # a here-string is its own bashism; blank it so the << test below
        # cannot read it as a here-document
        if (index(line, "<<<") > 0) {
            printf "line %d: herestring (<<<) is a bashism\n", FNR
            bad = 1
            gsub(/<<</, "___", line)
        }
        if (opens_heredoc(line)) next
        sub(/[ \t]+#.*/, "", line)
        code = line
        gsub(/\047[^\047]*\047/, "STR", code)
        gsub(/"[^"]*"/, "STR", code)
        gsub(/\[\[:[a-z]+\]\]/, "CLASS", code)
        gsub(/\[\[:[a-z]+:\]\]/, "CLASS", code)
        if (code ~ /\[\[/)                                { printf "line %d: [[ ]] is a bashism\n", FNR; bad = 1 }
        if (code ~ /(^|[^$])\(\(/)                        { printf "line %d: (( )) is a bashism\n", FNR; bad = 1 }
        if (code ~ /(^|[ \t;&|])local[ \t]/)              { printf "line %d: local is not POSIX\n", FNR; bad = 1 }
        if (code ~ /(^|[ \t;&|])(declare|typeset|readarray|mapfile)[ \t]/) { printf "line %d: bash builtin is not POSIX\n", FNR; bad = 1 }
        if (code ~ /(^|[ \t;&|])function[ \t]+[A-Za-z_]/) { printf "line %d: function keyword is a bashism\n", FNR; bad = 1 }
        if (code ~ /(^|[ \t;&|])[A-Za-z_][A-Za-z0-9_]*=\(/) { printf "line %d: array assignment is a bashism\n", FNR; bad = 1 }
        if (code ~ /(^|[ \t;&|])(echo|printf)[ \t]+-e[ \t]/) { printf "line %d: echo -e is not POSIX\n", FNR; bad = 1 }
        if (line ~ /\$[\047]/)                            { printf "line %d: ANSI-C quoting ($) is a bashism\n", FNR; bad = 1 }
        if (line ~ /\$\{[A-Za-z_][A-Za-z0-9_]*(,,|\^\^|:[0-9])/) { printf "line %d: ${x...} is a bashism\n", FNR; bad = 1 }
    }
    END { exit bad }
    ' "$1"
}
while IFS= read -r _f; do
    [ -f "$_f" ] || continue
    # check.sh itself is the checker: its awk program quotes these patterns
    [ "$_f" = tools/check.sh ] && continue
    if ! bashism_scan "$_f" >/tmp/bashism.out 2>&1; then
        echo "FAILED: bashism in $_f (the target /bin/sh rejects it)"
        head -5 /tmp/bashism.out
        _rc=1
    fi
done <<EOF
$_scripts
EOF

# The overlay moved from the "user" category to "extra". A path that still says
# apk/user does not fail loudly: apk just cannot reach it and everything falls
# back to --allow-untrusted, so the install looks fine and every package is
# unsigned.
if grep -n 'apk/user' chimera-install.sh | grep -v '^[0-9]*:[[:space:]]*#' >/dev/null 2>&1; then
    echo "FAILED: the installer still points at apk/user; the category is extra"
    grep -n 'apk/user' chimera-install.sh | head -3
    _rc=1
fi

[ -z "$_notes" ] || echo "shellcheck (advisory):$_notes"
echo "checked $_n script(s)${_strict:+ (strict:$_strict)}"
[ "$_rc" = 0 ] && echo "OK" || echo "FAILURES"
exit $_rc
