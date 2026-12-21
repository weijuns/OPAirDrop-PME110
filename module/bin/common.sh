#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
MODDIR=${MODDIR:-/data/adb/modules/opairshare_pme110}
STATE=${STATE:-/data/adb/opairshare_pme110}
EXPECTED_KERNEL=6.12.69-android16-6-g242e1a07f878-ab15865446-4k
EXPECTED_MOSEY=27391
BUNDLED_MOSEY=90343
SUPPORTED_MOSEY_VERSIONS="27391 60715 90343"
KERNEL_MODULE=$MODDIR/kernel/15865446/mtk_wonder_bind.ko
case $(uname -r) in
    6.12.69-android16-6-gb1d12d482d76-ab16966461-4k)
        EXPECTED_KERNEL=6.12.69-android16-6-gb1d12d482d76-ab16966461-4k
        EXPECTED_MOSEY=60715
        KERNEL_MODULE=$MODDIR/kernel/16966461/mtk_wonder_bind.ko
        ;;
esac
active_mosey_version() {
    cmd package list packages --show-versioncode --user 0 com.google.android.mosey 2>/dev/null |
        awk '$1=="package:com.google.android.mosey" && $2~/^versionCode:[0-9]+$/ {sub(/^versionCode:/,"",$2); print $2; exit}'
}
mosey_version_supported() {
    _ver=${1:-}
    [ -n "$_ver" ] || return 1
    case " $SUPPORTED_MOSEY_VERSIONS " in
        *" $_ver "*) return 0 ;;
        *) return 1 ;;
    esac
}
DAEMON_SHA=c56a69c00500d3bf91063560e2452b4d6e216ff63b659831b3cae2f01e75d827
FFI_SHA=ec8f58c686046788bacb628793c83c28f7659e524cf23afaf5511bf32af5447a
mkdir -p "$STATE"
chmod 0700 "$STATE"
check_hash() { [ "$(sha256sum "$1" 2>/dev/null | awk '{print $1}')" = "$2" ]; }
compatible() {
    [ "$(getprop ro.product.model)" = PME110 ] &&
    [ "$(getprop ro.board.platform)" = mt6993 ] &&
    [ "$(uname -r)" = "$EXPECTED_KERNEL" ]
}
enabled() { [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]; }
start_daemon() {
    check_hash /data/moapp/mosey_server "$DAEMON_SHA" || return 1
    check_hash /data/moapp/lib64/libmosey_daemon_ffi.so "$FFI_SHA" || return 1
    if [ "$EXPECTED_MOSEY" = 60715 ]; then
        [ -s "$MODDIR/payload/native/libmosey_local_service.so" ] || return 1
        setsid /system/bin/sh -c 'echo $$ > /sys/fs/cgroup/cgroup.procs 2>/dev/null || true; exec env LD_PRELOAD="$1" /data/moapp/mosey_server' sh "$MODDIR/payload/native/libmosey_local_service.so" &
    else
        setsid /system/bin/sh -c 'echo $$ > /sys/fs/cgroup/cgroup.procs 2>/dev/null || true; exec env -u LD_PRELOAD /data/moapp/mosey_server' sh &
    fi
}
# Android shellCommand transfers stdout/stderr FDs to system_server. Private
# module log files cannot be passed through Binder; capture via a pipe first.
run_framework() {
    framework_output=$("$@" 2>&1)
    framework_status=$?
    [ -z "$framework_output" ] || printf '%s\n' "$framework_output"
    return "$framework_status"
}
