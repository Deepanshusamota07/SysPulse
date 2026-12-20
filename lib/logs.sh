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
