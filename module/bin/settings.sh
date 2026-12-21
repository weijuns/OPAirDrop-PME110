#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
MODDIR=${0%/bin/*}
. "$MODDIR/bin/common.sh"
json() {
    awk 'BEGIN {printf "{"; for(i=1;i<ARGC;i+=2){if(i>1)printf ",";q(ARGV[i]);printf ":";q(ARGV[i+1])}print "}";exit}
    function q(s,j,c){printf "\"";for(j=1;j<=length(s);j++){c=substr(s,j,1);if(c=="\\")printf "\\\\";else if(c=="\"")printf "\\\"";else if(c=="\n")printf "\\n";else if(c=="\r")printf "\\r";else if(c=="\t")printf "\\t";else if(c~/[[:cntrl:]]/)printf "?";else printf "%s",c}printf "\""}' "$@"
}
read_setting() { value=$(settings get global "$1"); [ "$value" = null ] && value=; printf '%s' "$value"; }
decode() {
    [ -n "$1" ] || return 0
    # Hex is used throughout the command boundary; never evaluate user input.
    esc=$(printf '%s' "$1" | sed 's/../\\x&/g')
    if [ -x /data/adb/ksu/bin/busybox ]; then
        /data/adb/ksu/bin/busybox printf '%b' "$esc"
    elif [ -x /data/adb/magisk/busybox ]; then
        /data/adb/magisk/busybox printf '%b' "$esc"
    else
        printf '%b' "$esc"
    fi
}
app_state() {
    if pidof "$1" >/dev/null; then echo running
    elif pm path "$1" 2>/dev/null | grep -q '^package:'; then echo idle
    else echo not_installed; fi
}
status() {
    kernel=$(uname -r)
    mosey_version=$(active_mosey_version)
    mosey_supported=off
    mosey_version_supported "$mosey_version" && mosey_supported=on
    last_error=
    if [ -f "$STATE/last-error.txt" ]; then
        last_error=$(head -n 1 "$STATE/last-error.txt" 2>/dev/null)
    fi
    follow=off
    [ "$(read_setting opairshare_follow_oshare)" = on ] && follow=on
    case "$(settings get system oshare_state 2>/dev/null)" in
        0) visibility=closed;;
        1) visibility=everyone;;
        2) visibility=contacts;;
        *) visibility=unknown;;
    esac
    mode=$(read_setting opairshare_share_mode)
    case "$mode" in quickshare|oshare|both) ;; *) mode=both;; esac
    active=$(getprop debug.opairshare.share_mode)
    case "$active" in quickshare|oshare|both) ;; *) active=both;; esac
    wifi5g_mode=$(read_setting opairshare_wifi5g_mode)
    case "$wifi5g_mode" in coexist|disconnect5g) ;; *) wifi5g_mode=disconnect5g;; esac
    awdl_channel=$(dumpsys activity service com.google.android.mosey/.ExternalSharingService 2>/dev/null | sed -n 's/.*OPAIRSHARE_NATIVE .*activeChannel=\([0-9]*\).*/\1/p' | head -n 1)
    [ "$awdl_channel" = 0 ] && awdl_channel=
    awdl=idle; pidof mosey_server >/dev/null && awdl=running
    ready=off
    service check com.google.android.moseyservice.IMoseyService/default 2>/dev/null | grep -q ': found$' && ready=on
    session=off; ip link show mosey0 2>/dev/null | grep -q '<[^>]*UP' && session=on
    callback=off; pidof com.google.android.mosey >/dev/null && callback=on
    version=$(sed -n 's/^version=//p' "$MODDIR/module.prop")
    if [ "${1:-}" = summary ]; then
        json version "$version" share_mode "$mode" share_mode_active "$active" wifi5g_mode "$wifi5g_mode" \
            kernel "$kernel" expected_kernel "$EXPECTED_KERNEL" mosey_version "$mosey_version" expected_mosey "$EXPECTED_MOSEY" \
            mosey_supported "$mosey_supported" supported_mosey "$SUPPORTED_MOSEY_VERSIONS" last_error "$last_error" \
            follow_oshare "$follow" visibility "$visibility" ready "$ready" session "$session" channel "$awdl_channel" \
            callback "$callback" awdl "$awdl" quickshare "$(app_state com.google.android.mosey)" oshare "$(app_state com.coloros.oshare)"
        return
    fi
    custom=$(decode "$(read_setting opairshare_airdrop_name_hex)")
    default=$(getprop ro.vendor.oplus.market.enname)
    [ -n "$default" ] || default=$(getprop ro.product.model)
    directory=$(decode "$(read_setting opairshare_receive_directory_hex)")
    json coexist on scope auto profile fast autostart on version "$version" \
        kernel "$kernel" expected_kernel "$EXPECTED_KERNEL" mosey_version "$mosey_version" expected_mosey "$EXPECTED_MOSEY" \
        mosey_supported "$mosey_supported" supported_mosey "$SUPPORTED_MOSEY_VERSIONS" last_error "$last_error" \
        follow_oshare "$follow" visibility "$visibility" \
        share_mode "$mode" share_mode_active "$active" wifi5g_mode "$wifi5g_mode" \
        airdrop_name "${custom:-$default}" airdrop_name_default "$default" airdrop_name_custom "$custom" \
        receive_directory "$directory" ready "$ready" editable on session "$session" \
        frequency '' channel "$awdl_channel" network '' radio '' matcher '' pending '' phy '' mcs '' nss '' batch '' collect '' \
        callback "$callback" awdl "$awdl" quickshare "$(app_state com.google.android.mosey)" oshare "$(app_state com.coloros.oshare)"
}
write_hex() {
    case "$2" in *[!0-9a-fA-F]*|'') exit 2;; esac
    [ $(( ${#2} % 2 )) -eq 0 ] && [ "${#2}" -le 1024 ] || exit 2
    settings put global "$1" "$2" || exit 1
    status
}
logs() {
    for f in "$STATE/last-error.txt" "$STATE/boot.log" "$STATE/server.log" "$STATE/discovery-guard.log" "$STATE/oshare-install.log"; do
        [ -f "$f" ] || continue
        echo "=== ${f##*/} ==="; tail -n 100 "$f"
    done
}
case "${1:-status}" in
    status) status;;
    follow-oshare)
        case "$2" in on|off) ;; *) exit 2;; esac
        settings put global opairshare_follow_oshare "$2" || exit 1
        status;;
    name-set) write_hex opairshare_airdrop_name_hex "${2:-}";;
    name-reset) settings delete global opairshare_airdrop_name_hex >/dev/null; status;;
    receive-directory-set) write_hex opairshare_receive_directory_hex "${2:-}";;
    receive-directory-reset) settings delete global opairshare_receive_directory_hex >/dev/null; status;;
    share-mode)
        case "${2:-}" in quickshare|oshare|both) ;; *) exit 2;; esac
        settings put global opairshare_share_mode "$2" || exit 1
        if ! pidof com.google.android.mosey >/dev/null 2>&1 ||
            dumpsys activity service com.google.android.mosey/.ExternalSharingService 2>/dev/null | grep -q 'OPAIRSHARE_RECEIVE busy=0'; then
            setprop debug.opairshare.share_mode "$2" 2>/dev/null || true
        fi
        status;;
    wifi5g-mode)
        case "${2:-}" in coexist|disconnect5g) ;; *) exit 2;; esac
        settings put global opairshare_wifi5g_mode "$2" || exit 1
        setprop debug.opairshare.wifi5g_mode "$2" 2>/dev/null || true
        if [ "$2" = coexist ]; then
            if [ -f "$STATE/wifi5g-restricted" ]; then
                cmd wifi stop-restricting-auto-join-to-subscription-id >/dev/null 2>&1 || true
                cmd wifi start-scan >/dev/null 2>&1 || true
                rm -f "$STATE/wifi5g-restricted"
            fi
        else
            if [ ! -d /sys/class/net/ap0 ]; then
                sta_mhz=$(/system/bin/iw dev wlan0 link 2>/dev/null | sed -n 's/.*freq: \([0-9]*\).*/\1/p')
                case "$sta_mhz" in ''|*[!0-9]*) sta_mhz=0 ;; esac
                if [ "$sta_mhz" -ge 5150 ]; then
                    cmd wifi start-restricting-auto-join-to-subscription-id 99999 >/dev/null 2>&1 || true
                    touch "$STATE/wifi5g-restricted"
                fi
            fi
        fi
        status;;
    history) sh "$MODDIR/bin/speed-history.sh" status;;
    logs) logs;;
    export-summary)
        dir=/sdcard/Download/OPAirShare
        mkdir -p "$dir" || exit 1
        out="$dir/diagnostic-$(date +%Y%m%d-%H%M%S)-$$.json"
        status summary > "$out.tmp" && mv "$out.tmp" "$out" || { rm -f "$out.tmp"; exit 1; }
        json path "$out";;
    export-logs)
        out=/sdcard/Download/OPAirShare/opairdrop-pme110-$(date +%Y%m%d-%H%M%S).log
        mkdir -p /sdcard/Download/OPAirShare || exit 1
        { sh "$MODDIR/bin/doctor.sh"; logs; } > "$out" || exit 1
        json path "$out";;
    *) exit 2;;
esac
