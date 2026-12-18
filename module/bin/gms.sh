#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# Reimplementation of the feature filtering used by fei-ke's Unlock CN GMS.
set -eu
ACTION=${1:?prepare or mount}
BASE=${2:?module path}
case "$ACTION" in
prepare)
    while IFS= read -r path; do
        source="${GMS_ROOT:-}$path"
        [ -f "$source" ] || continue
        mkdir -p "$(dirname "$BASE/gms$path")"
        temporary="$BASE/gms$path.tmp"
        awk -f "$BASE/bin/gms-filter.awk" "$source" > "$temporary"
        mv -f "$temporary" "$BASE/gms$path"
    done < "$BASE/bin/gms-paths.txt"
    ;;
mount)
    while IFS= read -r path; do
        source="${GMS_ROOT:-}$path"
        overlay="$BASE/gms$path"
        [ -f "$overlay" ] && [ -f "$source" ] || continue
        cmp -s "$overlay" "$source" && continue
        mount -o ro,bind "$overlay" "$source" || exit 1
    done < "$BASE/bin/gms-paths.txt"
    ;;
*) exit 2;;
esac
