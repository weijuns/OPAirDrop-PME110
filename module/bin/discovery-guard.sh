#!/system/bin/sh
# Explicit native test session only. No boot installation, reboot, driver changes,
# global freezer changes, or fabricated peers. Keep an existing app alive by
# starting its existing service only after observing cached/frozen/missing state.
MODDIR=${0%/bin/*}
. "$MODDIR/bin/common.sh"
BASE=/data/adb/opairshare_pme110
mkdir -p "$BASE"
chmod 0700 "$BASE"
SELF=$MODDIR/bin/discovery-guard.sh
LOCK=$BASE/discovery-guard.lock
LOG=$BASE/discovery-guard.log
APP=com.google.android.mosey

owner_pid() {
    guard_pid=$(cat "$LOCK/pid" 2>/dev/null)
    case "$guard_pid" in ''|*[!0-9]*) return 1 ;; esac
    [ -r "/proc/$guard_pid/cmdline" ] || return 1
    tr '\000' ' ' < "/proc/$guard_pid/cmdline" |
        grep -Fq "$SELF run" || return 1
    echo "$guard_pid"
}

case "${1:-status}" in
    status)
        if active=$(owner_pid); then echo "guard=$active"; else echo 'guard=none'; fi
        echo "enabled=$(getprop debug.opairshare.nativenet)"
        tail -n 12 "$LOG" 2>/dev/null
        exit 0
        ;;
    stop)
        if active=$(owner_pid); then kill -TERM "$active"; echo "guard stop requested: $active";
        else echo 'guard=none'; fi
        exit 0
        ;;
    start)
        [ "$(id -u)" = 0 ] || { echo 'root required'; exit 1; }
        [ "$(getprop debug.opairshare.nativenet)" = 1 ] || { echo 'native test session is off'; exit 1; }
        if active=$(owner_pid); then echo "guard=$active (already running)"; exit 0; fi
        setsid /system/bin/sh "$SELF" run </dev/null >>"$LOG" 2>&1 &
        exit 0
        ;;
    run) ;;
    *) echo 'usage: mtk-discovery-guard.sh start|stop|status'; exit 2 ;;
esac

[ "$(id -u)" = 0 ] || exit 1
if ! mkdir "$LOCK" 2>/dev/null; then
    if owner_pid >/dev/null; then exit 0; fi
    # Give a concurrently starting owner time to write its pid before reclaiming.
    sleep 1
    if owner_pid >/dev/null; then exit 0; fi
    rm -f "$LOCK/pid"
    rmdir "$LOCK" 2>/dev/null || exit 1
    mkdir "$LOCK" 2>/dev/null || exit 1
fi
echo $$ > "$LOCK/pid"
cleanup() {
    if [ -f "$BASE/wifi5g-restricted" ]; then
        run_framework /system/bin/cmd wifi stop-restricting-auto-join-to-subscription-id >/dev/null 2>&1 || true
        run_framework /system/bin/cmd wifi start-scan >/dev/null 2>&1 || true
        rm -f "$BASE/wifi5g-restricted"
    fi
    if [ "$(cat "$LOCK/pid" 2>/dev/null)" = "$$" ]; then
        rm -f "$LOCK/pid"; rmdir "$LOCK" 2>/dev/null
    fi
}
trap 'exit 0' TERM INT HUP
trap cleanup EXIT
# Children must not remain in adbd's cgroup when USB changes.
# Root is already the current group on this phone; this is scoped to our process.
echo $$ > /sys/fs/cgroup/cgroup.procs || { echo 'cannot detach adbd cgroup'; exit 1; }
echo "$(date '+%F %T') guard started pid=$$"
last_app=$(pidof "$APP" | awk '{print $1}')
last_server=$(pidof mosey_server | awk '{print $1}')
last_softap=
sync_wifi5g_prop() {
    mode=$(getprop debug.opairshare.wifi5g_mode)
    case "$mode" in
        coexist|disconnect5g) ;;
        *)
            mode=$(run_framework /system/bin/settings get global opairshare_wifi5g_mode 2>/dev/null)
            case "$mode" in coexist|disconnect5g) ;; *) mode=disconnect5g ;; esac
            setprop debug.opairshare.wifi5g_mode "$mode" 2>/dev/null || true
            ;;
    esac
}
update_softap_prop() {
    if [ -d /sys/class/net/ap0 ]; then
        ap_mhz=$(/system/bin/iw dev ap0 info 2>/dev/null | sed -n 's/.*channel [0-9]* (\([0-9]*\) MHz).*/\1/p')
        case "$ap_mhz" in
            24[0-8][0-9]) desired_softap=0 ;;
            5[0-9][0-9][0-9]|6[0-9][0-9][0-9]) desired_softap=1 ;;
            *)
                # ap0 may still be in REQING_CHANNEL waiting for mosey0 to vacate its band;
                # inspect the latest configured SoftAP band instead of blindly assuming 5 GHz.
                ap_cfg=$(dumpsys wifi 2>/dev/null | awk '/mCurrentSoftApConfiguration:/{f=1} f && /Channels =/{line=$0; f=0} END{print line}')
                case "$ap_cfg" in
                    *2=*|*4=*) desired_softap=1 ;;
                    *1=*) desired_softap=0 ;;
                    *) desired_softap= ;;
                esac
                ;;
        esac
    else
        desired_softap=
    fi
    if [ "$desired_softap" != "$last_softap" ]; then
        setprop debug.opairshare.softap_5g "$desired_softap" 2>/dev/null || true
        last_softap=$desired_softap
    fi
}
reconcile_wifi5g_mode() {
    sync_wifi5g_prop
    if [ "$mode" = disconnect5g ] && [ "$last_softap" != 1 ]; then
        sta_mhz=$(/system/bin/iw dev wlan0 link 2>/dev/null | sed -n 's/.*freq: \([0-9]*\).*/\1/p')
        case "$sta_mhz" in ''|*[!0-9]*) sta_mhz=0 ;; esac
        if [ "$sta_mhz" -ge 5150 ]; then
            echo "$(date '+%F %T') wifi5g_mode=disconnect5g pausing 5GHz STA (freq=${sta_mhz}MHz) for fast Ch149"
            run_framework /system/bin/cmd wifi start-restricting-auto-join-to-subscription-id 99999 >/dev/null 2>&1 || true
            touch "$BASE/wifi5g-restricted"
        fi
    elif [ -f "$BASE/wifi5g-restricted" ]; then
        echo "$(date '+%F %T') wifi5g_mode=$mode softap=$last_softap restoring Wi-Fi auto-join"
        run_framework /system/bin/cmd wifi stop-restricting-auto-join-to-subscription-id >/dev/null 2>&1 || true
        run_framework /system/bin/cmd wifi start-scan >/dev/null 2>&1 || true
        rm -f "$BASE/wifi5g-restricted"
    fi
}
while [ "$(getprop debug.opairshare.nativenet)" = 1 ] && [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]; do
    update_softap_prop
    reconcile_wifi5g_mode
    if [ ! -d /sys/class/ieee80211/wonder ]; then
        echo "$(date '+%F %T') wonder binding missing; stopping without loading modules"
        exit 1
    fi
    server_pid=$(pidof mosey_server | awk '{print $1}')
    if [ -z "$server_pid" ]; then
        if ! check_hash /data/moapp/lib64/libmosey_daemon_ffi.so "$FFI_SHA"; then
            echo "$(date '+%F %T') unexpected FFI; stopping"; exit 1
        fi
        echo "$(date '+%F %T') daemon missing; starting"
        start_daemon >>"$BASE/server.log" 2>&1 </dev/null || exit 1
        sleep 2
        server_pid=$(pidof mosey_server | awk '{print $1}')
    fi
    app_pid=$(pidof "$APP" | awk '{print $1}')
    adj=0
    frozen=0
    if [ -n "$app_pid" ]; then
        adj=$(cat "/proc/$app_pid/oom_score_adj" 2>/dev/null)
        case "$adj" in ''|-|*[!0-9-]*) adj=0 ;; esac
        group=$(awk -F: '$1 == 0 {print $3}' "/proc/$app_pid/cgroup" 2>/dev/null)
        if [ -n "$group" ]; then
            frozen=$(awk '$1 == "frozen" {print $2}' "/sys/fs/cgroup$group/cgroup.events" 2>/dev/null)
        fi
    fi
    reason=
    if [ -z "$app_pid" ]; then reason=missing;
    elif [ "$frozen" = 1 ]; then reason=frozen;
    elif [ "$adj" -ge 900 ]; then reason=cached;
    elif [ -n "$last_server" ] && [ "$server_pid" != "$last_server" ]; then reason=daemon_changed; fi
    if [ -n "$reason" ]; then
        echo "$(date '+%F %T') restore reason=$reason app=$app_pid adj=$adj frozen=$frozen daemon=$server_pid"
        if [ "$reason" = daemon_changed ] && [ -n "$app_pid" ]; then
            run_framework /system/bin/am force-stop "$APP"
            sleep 1
        fi
        # DURATION is milliseconds. A short admission window, not a permanent exemption.
        run_framework /system/bin/cmd deviceidle tempwhitelist -u 0 -d 20000 "$APP"
        run_framework /system/bin/pm enable "$APP/.ExternalSharingService"
        run_framework /system/bin/am startservice --user 0 -n "$APP/.ExternalSharingService"
    fi
    if [ "$app_pid" != "$last_app" ] || [ "$server_pid" != "$last_server" ]; then
        echo "$(date '+%F %T') processes app=$app_pid daemon=$server_pid"
    fi
    last_app=$app_pid
    last_server=$server_pid
    sleep 3
done
echo "$(date '+%F %T') native test flag off; guard stopped"
