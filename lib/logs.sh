validate_log() {
    [[ -f $1 && -r $1 ]] || die 1 "Cannot read log $1"
    [[ -n $2 && $2 != *$'\n'* ]] || die 2 'Expected single-line text'
}

scan_log() {
    local matches rc
    validate_log "$@"
    matches=$(tail -n "$lines" -- "$1" | grep -aF -- "$2") || {
        rc=$?
        ((rc == 1)) && return 3
        return 1
    }
    say "$matches"
}

follow_log() {
    validate_log "$@"
    tail -n 0 -F -- "$1" | while IFS= read -r line; do
        if [[ $line == *"$2"* ]]; then say "$line"; fi
    done
}
