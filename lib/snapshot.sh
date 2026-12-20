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
