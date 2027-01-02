#!/bin/sh
# Rebuild the single-file installer from the modules under src/.
# The published artifact stays chimera-install.sh so the live ISO and the
# curl/fetch one-liners keep working; edit src/*.sh, never the generated file.
#   tools/build-installer.sh          rebuild chimera-install.sh
#   tools/build-installer.sh --check  fail if chimera-install.sh is out of date
set -eu
cd "$(dirname "$0")/.." || exit 1

_out=$(mktemp "${TMPDIR:-/tmp}/chimera-install.XXXXXX") || exit 1
trap 'rm -f "$_out"' EXIT HUP INT TERM

for _m in src/*.sh; do
    [ -f "$_m" ] || continue
    cat "$_m" >>"$_out"
done
chmod 644 "$_out"

if [ "${1:-}" = --check ]; then
    if ! cmp -s "$_out" chimera-install.sh; then
        echo "chimera-install.sh is out of date with src/; run tools/build-installer.sh" >&2
        exit 1
    fi
    echo "chimera-install.sh matches src/"
else
    mv "$_out" chimera-install.sh
    trap - EXIT HUP INT TERM
    echo "built chimera-install.sh from $(set -- src/*.sh; echo "$#") modules"
fi
