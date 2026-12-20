metrics() {
    local probe load uptime memory
    [[ -x $root/build/probe ]] || die 1 'Run make to build the probe'
    probe=$("$root/build/probe")
    read -r load _ < /proc/loadavg
    read -r uptime _ < /proc/uptime
    memory=$(awk '/^MemAvailable:/ {print int($2/1024)}' /proc/meminfo)
    say "$probe"
    say "memory_available_mib=${memory:-unknown} uptime_sec=${uptime%.*} load_1m=$load"
}

watch_pid() {
    local pid=$1 sample i=0
    [[ $pid =~ ^[1-9][0-9]{0,8}$ ]] || die 2 'Expected positive PID'
    while :; do
        sample=$(ps -p "$pid" -o pid=,stat=,pcpu=,rss=,comm=) ||
            die 3 "PID $pid unavailable"
        say "$(date -u +%FT%TZ) $sample"
        ((++i))
        if ((count && i >= count)); then break; fi
        sleep "$interval"
    done
}
