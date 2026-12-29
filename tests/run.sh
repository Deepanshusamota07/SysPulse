#!/usr/bin/env bash
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
export XDG_CONFIG_HOME=$tmp/config XDG_STATE_HOME=$tmp/state
store="$tmp/private store"
cli=$PWD/bin/syspulse
cd "$tmp"
s() { "$cli" --store "$store" "$@"; }
checks=0
expect() {
    local want=$1 rc=0
    shift
    "$@" >out 2>err || rc=$?
    if ((rc != want)); then
        printf 'FAIL %s returned %d, expected %d\n' "$*" "$rc" "$want"
        cat err
        exit 1
    fi
    ((++checks))
}

expect 0 s --help
expect 2 s bad
expect 2 s --count 08 watch $$
expect 2 s watch -1
expect 3 s watch 99999999
expect 0 s --count 2 watch $$
[[ $(wc -l <out) == 2 ]]
expect 0 s --plain status
grep -q root_available_mib out
[[ $(<out) != *$'\033'* ]]
expect 0 s --color always status
[[ $(<out) == *$'\033'* ]]
expect 0 s --quiet status
[[ ! -s out ]]
printf 'lines=1\n' >cfg
printf 'old\na.b\n' >log
expect 3 "$cli" --config cfg logs log old
expect 0 "$cli" --config cfg --lines 2 logs log old
expect 3 s logs log 'a.*'
expect 0 s logs log 'a.b'
printf final >partial
expect 0 s logs partial final
[[ $(<out) == final ]]
expect 1 s logs missing x
echo 'count=$(touch owned)' >cfg
expect 2 "$cli" --config cfg status
[[ ! -e owned ]]
timeout 5 "$cli" follow log 'x.y' >live &
watcher=$!
for ((i=0; i<30; i++)); do
    sleep 0.1
    echo 'x.y' >>log
    if grep -qFx x.y live; then break; fi
done
kill "$watcher" 2>/dev/null || :
wait "$watcher" || :
grep -qFx x.y live

mkdir 'my data'
echo value >'my data/.hidden'
ln -s .hidden 'my data/link'
expect 0 s --dry-run snapshot 'my data'
[[ ! -e $store ]]
expect 2 s snapshot .
expect 0 s snapshot 'my data'
id=$(<out)
[[ $(s list) == "$id" && -s $store/$id/status ]]
expect 2 s restore ../bad dest
expect 0 s --dry-run restore "$id" dest
[[ ! -e dest ]]
expect 0 s restore "$id" dest
diff -r 'my data' dest
[[ -L dest/link ]]
expect 1 s restore "$id" dest
expect 0 s restore "$id" $'dest\n'
[[ -f $'dest\n/.hidden' ]]
(
    flock -n 8
    expect 75 s snapshot 'my data'
) 8<"$store"
echo changed >>"$store/$id/data.tar.gz"
expect 1 s restore "$id" broken
[[ ! -e broken ]]
expect 0 s status
grep -Eq '^root_available_mib=[0-9]+$' out
grep -Fq "kernel=$(uname -r) arch=$(uname -m)" out
echo "PASS ($checks exit checks plus locking, live follow and content assertions)"
