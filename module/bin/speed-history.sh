#!/system/bin/sh
# Live link counters only. Discovery packets are not file transfers.
net=/sys/class/net/mosey0
sample() {
    read -r index < "$net/ifindex" || return 1
    read -r tx < "$net/statistics/tx_bytes" || return 1
    read -r rx < "$net/statistics/rx_bytes" || return 1
    read -r uptime rest < /proc/uptime || return 1
    read -r current < "$net/ifindex" || return 1
    [ "$index" = "$current" ] && [ -n "$tx" ] && [ -n "$rx" ] || return 1
    case "$index$tx$rx" in *[!0-9]*) return 1;; esac
    printf '{"index":%s,"tx":%s,"rx":%s,"uptime":%s}' "$index" "$tx" "$rx" "$uptime"
}
counters=$(sample 2>/dev/null) || counters=null
printf '{"recorder":"off","live":{},"history":[],"counters":%s}\n' "$counters"
