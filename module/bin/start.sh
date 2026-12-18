#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
MODDIR=${0%/bin/*}
. "$MODDIR/bin/common.sh"
enabled && compatible || exit 1
COLD_START=${1:-}
APP=com.google.android.mosey

# Android soft reboots restart apps and system_server but preserve root shell
# processes. Reset the stale guard and daemon so the new host process starts
# against a session created by this boot.
if [ "$COLD_START" = boot ]; then
    echo "$(date '+%F %T') cold start: replacing stale guard, daemon and Mosey process"
    sh "$MODDIR/bin/discovery-guard.sh" stop >/dev/null 2>&1 || true
    n=0
    while [ "$n" -lt 8 ]; do
        state=$(sh "$MODDIR/bin/discovery-guard.sh" status 2>/dev/null | sed -n '1p')
        [ "$state" = "guard=none" ] && break
        n=$((n + 1))
        sleep 1
    done
    state=$(sh "$MODDIR/bin/discovery-guard.sh" status 2>/dev/null | sed -n '1p')
    old_guard=${state#guard=}
    case "$old_guard" in
        ''|none|*[!0-9]*) ;;
        *)
            kill -KILL "$old_guard" 2>/dev/null || true
            sleep 1
            ;;
    esac
    daemon_pids=$(pidof mosey_server 2>/dev/null || true)
    if [ -n "$daemon_pids" ]; then
        echo "$(date '+%F %T') stopping persistent pre-reboot daemon pid=$daemon_pids"
        kill -TERM $daemon_pids 2>/dev/null || true
        n=0
        while [ "$n" -lt 8 ]; do
            pidof mosey_server >/dev/null 2>&1 || break
            n=$((n + 1))
            sleep 1
        done
        daemon_pids=$(pidof mosey_server 2>/dev/null || true)
        if [ -n "$daemon_pids" ]; then
            kill -KILL $daemon_pids 2>/dev/null || true
            sleep 1
        fi
    fi
fi
check_hash /data/moapp/mosey_server "$DAEMON_SHA" || exit 1
check_hash /data/moapp/lib64/libmosey_daemon_ffi.so "$FFI_SHA" || exit 1
if [ -d /sys/module/mtk_wonder_bind ]; then
    [ "$(cat /sys/module/mtk_wonder_bind/parameters/activate)" = Y ] || exit 1
else
    insmod "$KERNEL_MODULE" provider_node=/soc/pinctrl/eint0default wonder_node=/soc/pinctrl/camdefault activate=1 || exit 1
fi
[ -d /sys/class/ieee80211/wonder ] || exit 1
if ! pidof mosey_server >/dev/null; then
    start_daemon >> "$STATE/server.log" 2>&1 </dev/null || exit 1
fi
# Install the owned companion after boot. Never let a deferred LSPosed setup
# or exhausted retry counter block starting the AWDL daemon and Mosey service.
sh "$MODDIR/bin/install-oshare.sh" "$MODDIR" boot || {
    rc=$?
    echo "$(date '+%F %T') install-oshare.sh returned $rc; continuing startup"
}
setprop debug.opairshare.autodiscovery 1
setprop debug.opairshare.nativenet 1
setprop debug.opairshare.receiveonly 0
setprop debug.opairshare.receive.ready 1
wifi5g_mode=$(run_framework /system/bin/settings get global opairshare_wifi5g_mode 2>/dev/null)
case "$wifi5g_mode" in coexist|disconnect5g) ;; *) wifi5g_mode=disconnect5g ;; esac
setprop debug.opairshare.wifi5g_mode "$wifi5g_mode"
if [ "$COLD_START" = boot ]; then
    # A fresh process makes Mosey build its controller against the now-ready
    # system services and the daemon created by this boot.
    run_framework /system/bin/am force-stop "$APP" || exit 1
    sleep 1
fi
run_framework /system/bin/cmd deviceidle tempwhitelist -u 0 -d 20000 "$APP" || exit 1
run_framework /system/bin/pm enable "$APP/.ExternalSharingService" || exit 1
run_framework /system/bin/am startservice --user 0 -n "$APP/.ExternalSharingService" || exit 1
sh "$MODDIR/bin/discovery-guard.sh" start
