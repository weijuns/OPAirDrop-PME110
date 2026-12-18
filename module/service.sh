#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
MODDIR=${0%/*}
. "$MODDIR/bin/common.sh"
exec >> "$STATE/boot.log" 2>&1
enabled || { echo 'Module disabled or pending removal'; exit 1; }
compatible || {
    echo "Unsupported device or kernel: $(getprop ro.product.model) / $(getprop ro.board.platform) / $(uname -r)"
    echo "Expected PME110 / mt6993 / $EXPECTED_KERNEL"
    exit 1
}
n=0
while [ "$(getprop sys.boot_completed)" != 1 ]; do
    n=$((n+1)); [ "$n" -le 90 ] || exit 1; sleep 2
done
sh "$MODDIR/bin/start.sh" boot || exit 1
