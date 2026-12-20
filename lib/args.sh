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
