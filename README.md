# bazzite-backup

Scheduled, encrypted, deduplicated backups of user homes on
[Bazzite](https://bazzite.gg) and other Fedora Atomic desktops, using
[restic](https://restic.net) and btrfs snapshots. The backups go to a bucket on any
S3 storage, such as RustFS, MinIO, Backblaze B2 or AWS. Everything is encrypted on
your computer, so the storage cannot read file names or contents.

It exists because the immutable-desktop story covers the *system* (rpm-ostree
rolls back), but nothing ships for your *data* in `/var/home`.

## What it does

Twice a day, on AC power, when the storage answers:

1. writes rebuild manifests into each user's `~/.local/state/bazzite-backup/`
   (rpm-ostree status, flatpak lists, `/etc` diff, enabled units, Brewfile),
2. takes a read-only snapper snapshot of `/var/home`,
3. bind-mounts it at `/run/bazzite-backup/home` so restic sees stable paths,
4. runs `restic backup` on every user home plus `/etc` (configurable),
5. deletes the snapshot, records success, optionally pings healthchecks.io or ntfy,
6. once a week deletes old backups by your numbers, and checks a part of the data.

A backup that fails gives a notice on the desktop. So does a computer that has not
made a backup for three days.

## Start here

**[The setup guide](docs/setup.md)** goes from nothing to a working backup and a
restored file. Then read [how to get files back](docs/restore.md) once, before you
need it.

## Commands

| Command | What it does |
|---|---|
| `backup status` | last success, next run, how many backups, and what is wrong, if anything |
| `backup history [path]` | lists the backups, or those that hold this file or folder |
| `backup restore <path> [--from <backup>]` | brings a file or folder back beside the original |
| `backup open` | shows all backups as folders, until Ctrl-C |
| `backup delete <backup>` | shows a backup, asks, and deletes it |
| `backup settings` | opens the settings, checks them, and applies the schedule |
| `backup run` | backs up now |
| `backup init [options]` | sets it up, or changes the bucket or key |
| `backup restic <args>` | any other restic command on these backups |

`backup` is short for `bazzite-backup`, and both work. When another program has the
short name already, the installer leaves that alone.

More: [every setting](docs/configuration.md), [several computers](docs/family-machines.md).

## Files on the machine

| Path | Content |
|---|---|
| `/usr/local/bin/bazzite-backup` | the program |
| `/etc/bazzite-backup/config` | settings ([reference](docs/configuration.md)) |
| `/etc/bazzite-backup/secrets` | key and secret of the bucket, mode 0600 |
| `/etc/bazzite-backup/repo-password` | password of the backups, mode 0600 |
| `/etc/bazzite-backup/old-restic-server/` | only after a move from version 0.1.0: its settings and login |
| `/etc/bazzite-backup/excludes` | exclude patterns, `~/` expands per user |
| `/etc/systemd/system/bazzite-backup*` | the schedule, the notices |
| `/var/lib/bazzite-backup/` | when runs went well or failed, for `status` |

Everything lives under `/etc`, `/usr/local` and `/var`, which persist across
rpm-ostree image updates.

`sudo ./uninstall.sh` removes the program and keeps the settings and the password.
With `--purge` it deletes those too. The backups in the bucket stay in both cases.

## Requirements

restic, snapper, curl, jq, fuse, systemd. Bazzite ships all of them (restic on the `-dx`
images; install it with `brew install restic` or layer it otherwise). Works
without snapper or btrfs too, then it reads the live tree.

Backups to a restic server are no longer supported. Version 0.1.0 still does that:
it stays under its tag `v0.1.0`. The setup guide says how to move.

## License

MIT
