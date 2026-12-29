#!/usr/bin/env bash
set -euo pipefail
umask 077
export LC_ALL=C

# Native implementation. Keep the quoted delimiter so Bash leaves C intact.
native_source() {
    cat <<'END_NATIVE_C'
#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <sys/statvfs.h>
#include <sys/utsname.h>

int main(void)
{
    struct utsname host;
    struct statvfs disk;
    if (uname(&host) || statvfs("/", &disk)) {
        perror("probe");
        return 1;
    }
    printf("host=%s kernel=%s arch=%s\n", host.nodename, host.release, host.machine);
    printf("root_available_mib=%.0Lf\n",
           (long double)disk.f_bavail * disk.f_frsize / 1048576);
    return fflush(stdout) || ferror(stdout);
}
END_NATIVE_C
}

# Compile once per source revision. Publish atomically for concurrent runs.
prepare_engine() {
    local cache digest
    cache="${XDG_CACHE_HOME:-$HOME/.cache}/syspulse"
    digest=$(native_source | sha256sum)
    engine="$cache/${digest%% *}"
    mkdir -p -- "$cache"
    if [[ ! -O $cache || -L $cache || $(stat -c %a -- "$cache") != 700 ]]; then
        printf 'Expected a private cache directory (0700) at %s\n' "$cache" >&2
        return 1
    fi
    if [[ ! -x $engine ]]; then
        (
            stage=$(mktemp -d -- "$cache/.compile.XXXXXXXX")
            trap 'rm -rf -- "$stage"' EXIT
            native_source | "${CC:-cc}" -std=c11 -O2 -Wall -Wextra -Wpedantic -x c - -o "$stage/program"
            mv -fT -- "$stage/program" "$engine"
        )
    fi
}

if [[ ${1-} == --build ]]; then
    prepare_engine
    exit 0
fi

die() { printf 'syspulse: %s\n' "$2" >&2; exit "$1"; }
say() { if ((!quiet)); then printf '%s%s%s\n' "$start" "$*" "$end"; fi; }

# --- Config ---
interval=2
count=1
lines=50
color=auto
store=${XDG_STATE_HOME:-$HOME/.local/state}/syspulse

load_config() {
    local row
    [[ -f $1 && -r $1 ]] || die 2 "Cannot read config $1"
    while IFS= read -r row || [[ -n $row ]]; do
        case $row in
            ''|'#'*) continue ;;
            interval=*|count=*|lines=*|color=*|store=*)
                printf -v "${row%%=*}" '%s' "${row#*=}" ;;
            *) die 2 "Invalid entry in $1" ;;
        esac
    done < "$1"
}

# --- Args ---
usage() {
    cat <<'HELP'
SysPulse | Linux diagnostics and recovery
Usage: syspulse [options] COMMAND [arguments]
  status             Host, disk, memory, uptime and load
  watch PID          Sample process state and resource usage
  logs FILE TEXT     Find literal text in recent lines
  follow FILE TEXT   Watch new matches through rotation
  snapshot DIR       Archive a directory and report
  list               Show snapshot IDs
  restore ID NEWDIR  Verify and recover into a new directory
Options:
  --config FILE   --color auto|always|never   --plain
  --interval SEC  --count N (0 = continuous watch)  --lines N
  --quiet   --dry-run   --store ABSOLUTE_PATH   --help
HELP
}
parse() {
    local config=${XDG_CONFIG_HOME:-$HOME/.config}/syspulse/config key
    dry=0 quiet=0 start= end=
    case ${1-} in
        --help|-h|help) usage; exit 0 ;;
        --config) (($# >= 2)) || die 2 'Missing config path'
            load_config "$2"; shift 2 ;;
        *) if [[ -e $config ]]; then load_config "$config"; fi ;;
    esac
    while (($#)); do
        case $1 in
            --dry-run) dry=1 ;;
            --quiet) quiet=1 ;;
            --plain) color=never ;;
            --interval|--count|--lines|--color|--store)
                (($# >= 2)) || die 2 "Missing value for $1"
                key=${1#--}
                printf -v "$key" '%s' "$2"; shift ;;
            --help|-h) usage; exit 0 ;;
            *) break ;;
        esac
        shift
    done
    [[ $count =~ ^(0|[1-9][0-9]{0,5})$ && $interval =~ ^[1-9][0-9]{0,4}$ &&
       $lines =~ ^[1-9][0-9]{0,5}$ ]] || die 2 'Invalid numeric option'
    case $color in
        auto) if [[ -t 1 && -z ${NO_COLOR-} ]]; then color=always; fi ;;
        always|never) ;;
        *) die 2 'Invalid color mode' ;;
    esac
    if [[ $color == always ]]; then start=$'\033[36m'; end=$'\033[0m'; fi
    command=${1-}
    case $command:$# in
        snapshot:2|restore:3|list:1|follow:3|status:1|logs:3|watch:2) ;;
        *) die 2 'Invalid command or arguments. Try --help' ;;
    esac
    shift
    params=("$@")
}

# --- Metrics ---
metrics() {
    local probe load uptime memory
    prepare_engine
    probe=$("$engine")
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

# --- Logs ---
validate_log() {
    [[ -f $1 && -r $1 && $1 != - ]] || die 1 "Cannot read log $1"
    [[ -n $2 && $2 != *$'\n'* ]] || die 2 'Expected single-line text'
}

match_lines() {
    local line found=3
    while IFS= read -r line || [[ -n $line ]]; do
        if [[ $line == *"$1"* ]]; then
            say "$line"
            found=0
        fi
    done
    return "$found"
}

scan_log() {
    local -a result
    validate_log "$@"
    tail -n "$lines" -- "$1" | match_lines "$2" || {
        result=("${PIPESTATUS[@]}")
        ((result[0] == 0)) || return 1
        return "${result[1]}"
    }
}

follow_log() {
    validate_log "$@"
    tail -n 0 -F -- "$1" | match_lines "$2"
}

# --- Snapshot ---
id_pattern='^[0-9]{8}T[0-9]{6}Z-[a-zA-Z0-9]{8}$'

# Preserve trailing newlines that command substitution would strip.
canonical() {
    IFS= read -r -d '' "$1" < <(realpath -z "$2" -- "$3") ||
        die 1 'Cannot resolve path'
}

resolve_store() {
    [[ $store == /* ]] || die 2 'Store must be absolute'
    canonical store -m "$store"
    [[ $store != / ]] || die 2 'Unsafe store'
}

lock_store() {
    [[ -d $store && -O $store && $(stat -c %a "$store") == 700 ]] ||
        die 1 'Store must be owned by you with mode 0700'
    exec 9<"$store"
    flock -n 9 || die 75 'Store busy'
}

stage() {
    work=$(mktemp -d -- "$1/.pending.XXXXXXXX")
    trap 'rm -rf -- "$work"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
}

snapshot() {
    local src id
    resolve_store
    [[ -d $1 ]] || die 1 'Expected a source directory'
    canonical src -e "$1"
    [[ $src != / && $store/ != "$src/"* && $src/ != "$store/"* ]] ||
        die 2 'Source and store must be separate'
    if ((dry)); then say "Would archive $src into $store"; return; fi
    mkdir -p -- "$store"
    lock_store
    stage "$store"
    id=$(date -u +%Y%m%dT%H%M%SZ)-${work##*.}
    (quiet=0; start= end=; metrics) > "$work/status"
    tar -czf "$work/data.tar.gz" -C "$src" .
    (cd "$work"; sha256sum data.tar.gz status > SHA256SUMS)
    mv -T -- "$work" "$store/$id"
    trap - EXIT
    say "$id"
}

list_snapshots() {
    local path
    resolve_store
    [[ -e $store ]] || return 0
    lock_store
    for path in "$store"/*; do
        if [[ -d $path && ${path##*/} =~ $id_pattern ]]; then say "${path##*/}"; fi
    done
}

restore() {
    local dir dest parent
    resolve_store
    [[ $1 =~ $id_pattern ]] || die 2 'Invalid snapshot ID'
    lock_store
    dir=$store/$1
    [[ -d $dir && ! -L $dir ]] || die 1 'Snapshot unavailable'
    [[ -n $2 && ! -e $2 && ! -L $2 ]] || die 1 'Destination must be new'
    canonical dest -m "$2"
    parent=${dest%/*}
    parent=${parent:-/}
    [[ ! -e $dest && ! -L $dest ]] || die 1 'Destination exists'
    [[ -d $parent && $dest/ != "$store/"* ]] || die 2 'Invalid destination'
    (cd "$dir" && sha256sum data.tar.gz status | cmp -s - SHA256SUMS) ||
        die 1 'Snapshot integrity check failed'
    if ((dry)); then say "Would restore $1 to $dest"; return; fi
    stage "$parent"
    mkdir "$work/tree"
    tar --no-same-owner -xzf "$dir/data.tar.gz" -C "$work/tree"
    mv -Tn -- "$work/tree" "$dest"
    [[ ! -d $work/tree ]] || die 1 'Destination appeared during recovery'
    say "Recovered $dest"
}

# --- Command dispatch ---
parse "$@"
case $command in
    snapshot) snapshot "${params[0]}" ;;
    restore) restore "${params[@]}" ;;
    list) list_snapshots ;;
    follow) follow_log "${params[@]}" ;;
    status) metrics ;;
    watch) watch_pid "${params[0]}" ;;
    logs) scan_log "${params[@]}" ;;
esac
