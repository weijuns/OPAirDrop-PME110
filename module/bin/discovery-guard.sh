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
POLL_SEC=10
POLL_AP_SEC=3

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
LAST_ERROR=$BASE/last-error.txt
fatal_stop() {
    _msg="[$(date '+%F %T')] [$1] $2"
    printf '%s\n' "$_msg" > "$LAST_ERROR"
    chmod 0644 "$LAST_ERROR" 2>/dev/null || true
    printf '%s\n' "$_msg"
    # Stop lingering daemon so the device does not keep burning CPU or overheating.
    _dp=$(pidof mosey_server 2>/dev/null)
    [ -n "$_dp" ] && kill -TERM $_dp 2>/dev/null || true
    exit 1
}
rm -f "$LAST_ERROR"
echo "$(date '+%F %T') guard started pid=$$ poll=${POLL_SEC}s"
init_mosey_ver=$(active_mosey_version)
if ! mosey_version_supported "$init_mosey_ver"; then
    fatal_stop "UNSUPPORTED_MOSEY" "检测到不支持的 Mosey 版本 ${init_mosey_ver:-未知}（已支持：${SUPPORTED_MOSEY_VERSIONS}），已自动停止守护进程以防卡顿发热。若被 Play 商店自动升级，请执行 pm uninstall-system-updates com.google.android.mosey 回退并关闭自动更新。"
fi

# Fast /proc-based PID validation to avoid forking pidof/awk/tr on every cycle.
pid_matches() {
    _p=$1
    _want=$2
    case "$_p" in ''|*[!0-9]*) return 1 ;; esac
    [ -r "/proc/$_p/comm" ] || return 1
    IFS= read -r _comm < "/proc/$_p/comm" 2>/dev/null || return 1
    if [ "$_comm" = "$_want" ]; then
        return 0
    fi
    # Android comm is truncated to 15 chars, so longer names (e.g. com.google.android.mosey)
    # check argv[0] directly from NUL-delimited cmdline without spawning tr.
    [ -r "/proc/$_p/cmdline" ] || return 1
    _cmd=
    IFS= read -r _cmd < "/proc/$_p/cmdline" 2>/dev/null || [ -n "$_cmd" ] || return 1
    [ "$_cmd" = "$_want" ]
}

# Writes the resolved PID to _pid_result without command-substitution subshell forks.
get_pid_cached() {
    _cached=$1
    _name=$2
    if pid_matches "$_cached" "$_name"; then
        _pid_result=$_cached
        return 0
    fi
    _pid_result=$(pidof "$_name" 2>/dev/null)
    read -r _pid_result _ <<EOF
$_pid_result
EOF
}

get_pid_cached "" "$APP"; last_app=$_pid_result
get_pid_cached "" mosey_server; last_server=$_pid_result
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
        # Skip spawning iw when wlan0 is not operstate=up (e.g. Wi-Fi disabled).
        wlan_state=down
        if [ -r /sys/class/net/wlan0/operstate ]; then
            read -r wlan_state < /sys/class/net/wlan0/operstate 2>/dev/null
        fi
        if [ "$wlan_state" = up ]; then
            sta_mhz=$(/system/bin/iw dev wlan0 link 2>/dev/null | sed -n 's/.*freq: \([0-9]*\).*/\1/p')
            case "$sta_mhz" in ''|*[!0-9]*) sta_mhz=0 ;; esac
            if [ "$sta_mhz" -ge 5150 ]; then
                echo "$(date '+%F %T') wifi5g_mode=disconnect5g pausing 5GHz STA (freq=${sta_mhz}MHz) for fast Ch149"
                run_framework /system/bin/cmd wifi start-restricting-auto-join-to-subscription-id 99999 >/dev/null 2>&1 || true
                touch "$BASE/wifi5g-restricted"
            fi
        fi
    elif [ -f "$BASE/wifi5g-restricted" ]; then
        echo "$(date '+%F %T') wifi5g_mode=$mode softap=$last_softap restoring Wi-Fi auto-join"
        run_framework /system/bin/cmd wifi stop-restricting-auto-join-to-subscription-id >/dev/null 2>&1 || true
        run_framework /system/bin/cmd wifi start-scan >/dev/null 2>&1 || true
        rm -f "$BASE/wifi5g-restricted"
    fi
}
read_app_state() {
    _p=$1
    adj=0
    frozen=0
    [ -n "$_p" ] || return 0
    if [ -r "/proc/$_p/oom_score_adj" ]; then
        read -r adj < "/proc/$_p/oom_score_adj" 2>/dev/null
        case "$adj" in ''|-|*[!0-9-]*) adj=0 ;; esac
    fi
    group=
    if [ -r "/proc/$_p/cgroup" ]; then
        while IFS=: read -r _hid _ctrl _path; do
            if [ "$_hid" = 0 ]; then
                group=$_path
                break
            fi
        done < "/proc/$_p/cgroup" 2>/dev/null
    fi
    if [ -n "$group" ] && [ -r "/sys/fs/cgroup$group/cgroup.events" ]; then
        while read -r _k _v; do
            if [ "$_k" = frozen ]; then
                frozen=$_v
                break
            fi
        done < "/sys/fs/cgroup$group/cgroup.events" 2>/dev/null
    fi
}
tick=0
restart_count=0
restart_window_start=0
last_wt_rx=
last_wt_tx=
wt_stall_ticks=0
last_stall_heal=0
while [ "$(getprop debug.opairshare.nativenet)" = 1 ] && [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ]; do
    tick=$((tick + 1))
    # Periodically re-check Mosey version & hook errors without impacting standby wakeups.
    if [ $((tick % 6)) -eq 0 ]; then
        cur_mosey_ver=$(active_mosey_version)
        if ! mosey_version_supported "$cur_mosey_ver"; then
            fatal_stop "UNSUPPORTED_MOSEY" "检测到不支持的 Mosey 版本 ${cur_mosey_ver:-未知}（已支持：${SUPPORTED_MOSEY_VERSIONS}），已自动停止守护进程以防卡顿发热。若被 Play 商店自动升级，请卸载更新回退并关闭自动更新。"
        fi
        hook_err_hits=$(logcat -d -s OShareAirDrop:E -t 80 2>/dev/null | grep -cE '(NoSuchMethodException|ClassNotFoundException|NoSuchFieldException)' || true)
        case "$hook_err_hits" in ''|*[!0-9]*) hook_err_hits=0 ;; esac
        if [ "$hook_err_hits" -ge 3 ]; then
            hook_err_sample=$(logcat -d -s OShareAirDrop:E -t 80 2>/dev/null | grep -m 1 -E '(NoSuchMethodException|ClassNotFoundException|NoSuchFieldException)' || true)
            fatal_stop "HOOK_ERROR" "检测到 OShareAirDrop 桥接 Hook 连续报错（疑似 Mosey 版本不兼容），已自动停止守护进程。详情：${hook_err_sample}"
        fi
    fi
    update_softap_prop
    reconcile_wifi5g_mode
    if [ ! -d /sys/class/ieee80211/wonder ]; then
        fatal_stop "WONDER_MISSING" "未检测到 MTK Wonder 绑定（/sys/class/ieee80211/wonder），已自动停止守护进程。"
    fi
    get_pid_cached "$last_server" mosey_server; server_pid=$_pid_result
    if [ -z "$server_pid" ]; then
        now_sec=$(date +%s)
        if [ "$restart_window_start" -eq 0 ] || [ $((now_sec - restart_window_start)) -gt 60 ]; then
            restart_window_start=$now_sec
            restart_count=1
        else
            restart_count=$((restart_count + 1))
        fi
        if [ "$restart_count" -ge 3 ]; then
            fatal_stop "DAEMON_CRASH_LOOP" "mosey_server 在 60 秒内连续退出 3 次，已自动停止守护进程以防卡顿发热，请查看日志排查。"
        fi
        if ! check_hash /data/moapp/lib64/libmosey_daemon_ffi.so "$FFI_SHA"; then
            fatal_stop "FFI_MISMATCH" "/data/moapp/lib64/libmosey_daemon_ffi.so 校验不匹配，已自动停止守护进程。"
        fi
        echo "$(date '+%F %T') daemon missing; starting (attempt=${restart_count}/3)"
        start_daemon >>"$BASE/server.log" 2>&1 </dev/null || fatal_stop "DAEMON_START_FAILED" "启动 mosey_server 失败，已自动停止守护进程。"
        sleep 2
        get_pid_cached "" mosey_server; server_pid=$_pid_result
    fi
    get_pid_cached "$last_app" "$APP"; app_pid=$_pid_result
    read_app_state "$app_pid"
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
    # Detect a frozen wondertap0 (daemon alive, 0 RX/TX movement for 4 polls) and self-heal once per 120s.
    if [ -n "$server_pid" ] && [ -r /sys/class/net/mosey0/operstate ] && [ -r /sys/class/net/wondertap0/statistics/rx_packets ] && [ -r /sys/class/net/wondertap0/statistics/tx_packets ]; then
        read -r wt_rx < /sys/class/net/wondertap0/statistics/rx_packets 2>/dev/null
        read -r wt_tx < /sys/class/net/wondertap0/statistics/tx_packets 2>/dev/null
        if [ -n "$last_wt_rx" ] && [ "$wt_rx" = "$last_wt_rx" ] && [ "$wt_tx" = "$last_wt_tx" ]; then
            wt_stall_ticks=$((wt_stall_ticks + 1))
            if [ "$wt_stall_ticks" -ge 4 ]; then
                now_heal=$(date +%s)
                if [ $((now_heal - last_stall_heal)) -ge 120 ]; then
                    echo "$(date '+%F %T') wondertap0 stalled (rx=$wt_rx tx=$wt_tx unchanged for ${wt_stall_ticks} polls); restarting mosey_server"
                    kill -TERM "$server_pid" 2>/dev/null || true
                    last_stall_heal=$now_heal
                fi
                wt_stall_ticks=0
            fi
        else
            wt_stall_ticks=0
        fi
        last_wt_rx=$wt_rx
        last_wt_tx=$wt_tx
    else
        last_wt_rx=
        last_wt_tx=
        wt_stall_ticks=0
    fi
    if [ -d /sys/class/net/ap0 ]; then
        sleep "$POLL_AP_SEC"
    else
        sleep "$POLL_SEC"
    fi
done
echo "$(date '+%F %T') native test flag off; guard stopped"
