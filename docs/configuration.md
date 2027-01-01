# Configuration reference

`backup init` writes `/etc/bazzite-backup/config`. Change it with `backup settings`,
which opens it in your editor, refuses wrong values, and applies the schedule. A value
with spaces needs quotes.

| Key | Default | Meaning |
|---|---|---|
| `SCHEDULE` | `'*-*-* 00,12:00'` | when to back up, as systemd writes times. See below |
| `KEEP_DAILY` | `14` | how many daily backups stay: the last one of each day |
| `KEEP_WEEKLY` | `8` | how many weekly ones |
| `KEEP_MONTHLY` | `12` | how many monthly ones. All three at 0 is refused |
| `WARN_AFTER_DAYS` | `3` | a notice comes, once a day, when no backup has succeeded for so many days |
| `RESTIC_REPOSITORY` | (required) | where the backups are: `s3:https://s3.example.com/<bucket>/<name>` |
| `HOME_ROOT` | `/var/home` | directory that contains user homes and is a btrfs subvolume |
| `BACKUP_USERS` | `auto` | space-separated user names, or `auto` = every dir in `HOME_ROOT` owned by uid >= 1000 |
| `EXTRA_PATHS` | `/etc` | extra roots, backed up live (not from the snapshot). Consider `/var/lib/libvirt`, `/var/lib/containers` |
| `SNAPPER_CONFIG` | `auto` | snapper config name covering `HOME_ROOT`; `auto` detects; `none` reads the live tree |
| `REACHABILITY_URL` | derived | URL probed before a run; any HTTP status = up. Derived from the repository URL when empty; set to `skip` to disable |
| `PING_URL` | empty | healthchecks.io check URL or ntfy topic URL |
| `PING_KIND` | `auto` | `healthchecks`, `ntfy`, or `auto` (ntfy when the URL contains "ntfy") |
| `NOTIFY_DESKTOP` | `true` | notices on the desktop |
| `BACKUP_TAG` | `bazzite-backup` | tag on every snapshot |

Secrets in `/etc/bazzite-backup/secrets` (0600): `AWS_ACCESS_KEY_ID`,
`AWS_SECRET_ACCESS_KEY`, optional `AWS_DEFAULT_REGION`.

`/etc/bazzite-backup/repo-password` holds the password of the backups. It is the only
file that is never backed up. Keep a copy in your password manager, and nowhere else.

## Excludes

`/etc/bazzite-backup/excludes`, one restic pattern per line, `#` comments. A
line starting with `~/` is expanded for every backed-up user, so `~/.cache`
becomes `/run/bazzite-backup/home/alice/.cache` and `.../bob/.cache`. Other
lines are passed to restic unchanged. Directories containing a `CACHEDIR.TAG`
are always skipped (`--exclude-caches`), which covers Go, Cargo, pip, and most
browser caches.

The shipped defaults exclude caches, trash, podman storage, Go module cache,
Steam game files and shader caches, `node_modules` and Rust `target` dirs.
Game *saves* and launcher configs stay included.

## Schedule

`SCHEDULE` takes a time as systemd writes it. Each run starts up to 30 minutes later,
and one that the computer slept through is caught up.

| Value | When |
|---|---|
| `'*-*-* 00,12:00'` | every day at 00:00 and 12:00 |
| `'*-*-* 20:00'` | every day at 20:00 |
| `hourly` | every hour |
| `'Mon..Fri 18:30'` | on working days at 18:30 |

To try one: `systemd-analyze calendar '*-*-* 20:00'`.

## How long backups stay

Once a week, after a good backup, those that none of the `KEEP_` numbers keeps are
deleted. Backups of other computers are never touched. After that 2 % of the data is
read and checked. When any of this fails, the backup itself still counts, and you get
a notice. `backup delete` deletes a single backup.

## When nothing runs

The service only starts on AC power (`ConditionACPower=true`) and only when
`REACHABILITY_URL` answers. Both are silent skips, not failures.

## Manifests

Each run writes `~/.local/state/bazzite-backup/` for every user:

| File | Rebuild use |
|---|---|
| `rpm-ostree-status.json` | image, layered packages (`requested-packages`) |
| `flatpaks-system.tsv`, `flatpaks-user.tsv` | `flatpak install` list with origins |
| `etc-config-diff.txt` | which `/etc` files differ from the image |
| `enabled-units.txt` | services you enabled |
| `Brewfile` | `brew bundle` if Homebrew is present |

## Multi-user machines

`BACKUP_USERS=auto` picks up every home. All users go into one repository as
one snapshot per run. Restore is per path, so one user's files can be restored
without touching another's. Manifests are written for every user.
