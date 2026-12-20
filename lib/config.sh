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
