scan_log() {
    local matches rc
    [[ -f $1 && -r $1 ]] || die 1 "Cannot read log $1"
    [[ -n $2 && $2 != *$'\n'* ]] || die 2 'Expected single-line text'
    matches=$(tail -n "$lines" -- "$1" | grep -aF -- "$2") || {
        rc=$?
        ((rc == 1)) && return 3
        return 1
    }
    say "$matches"
}
