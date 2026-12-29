# SysPulse

Linux diagnostics and directory recovery for a terminal or cron job.
A small C probe reads kernel and filesystem data. Bash handles sampling,
log filters and snapshot transactions. No daemon or root privileges required.

## Single-file usage

The executable and all application logic live in [`syspulse.sh`](syspulse.sh).
Copy just that file to a Linux machine and run `bash syspulse.sh --help`.
The original `bin/syspulse` command is a symlink to the same script.

Bash compiles the embedded C11 code on demand with `cc` and reuses it
under `${XDG_CACHE_HOME:-$HOME/.cache}/syspulse/`. Use a private, executable
cache directory. Make is optional for normal use.

## Build and try

Use Linux with procfs, Bash 4.4+, a C11 compiler, Make, GNU coreutils
and tar, gzip, procps, awk, diffutils and util-linux (flock).

```bash
make
make test
export PATH="$PWD/bin:$PATH"
syspulse status
syspulse --count 3 --interval 1 watch $$
syspulse --lines 100 logs README.md Linux
man -l man/syspulse.1
```

Use `syspulse follow /var/log/syslog ERROR` on a readable text log.
It follows new lines across rotation until Ctrl-C. Searches are literal
and case-sensitive. Watch columns are UTC time, PID, state, lifetime
CPU percentage, resident KiB and command name.

## Rehearse recovery

```bash
demo=$(mktemp -d)
mkdir "$demo/source"
echo healthy > "$demo/source/check"
export XDG_STATE_HOME="$demo/state"
id=$(syspulse --plain snapshot "$demo/source")
syspulse list
syspulse --dry-run restore "$id" "$demo/recovered"
syspulse restore "$id" "$demo/recovered"
diff -r "$demo/source" "$demo/recovered"
```

For nightly capture, adapt this crontab entry. The private store must
sit outside the source. Monitor disk space, as each run keeps a full copy.

```cron
15 2 * * * /opt/SysPulse/bin/syspulse --quiet --store /srv/backups/pulse snapshot /srv/app/config
```

## Configuration and design

Copy [the sample](syspulse.conf.example) to
`~/.config/syspulse/config` or pass `--config FILE` first.
Options precede the command and override literal key=value settings.
See [the manual](man/syspulse.1) for limits, paths and exit codes.

The metrics section combines the embedded C probe, procfs and ps.
The log commands share one matcher. The snapshot section locks the store
directory with flock, stages an archive, report and SHA-256 manifest, then
renames the completed directory. Recovery verifies both files before
extracting into a temporary sibling.

Use trusted local storage. Checksums detect corruption but anyone with
write access can replace the manifest. Pause writers for consistent copies.
This tool targets ordinary files, directories and symlinks. It does not
preserve ownership, ACLs or extended attributes, or provide a system image.
