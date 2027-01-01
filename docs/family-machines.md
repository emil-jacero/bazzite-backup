# Several computers

Each computer gets a bucket and a key of its own, as in step 1 of the
[setup guide](setup.md). So one that is lost or taken over cannot reach the backups
of the others. Give each one a password of its own too, and keep it in your password
manager under the name of the computer.

## Setup without questions

```
read -rsp 'secret of the key: ' BB_S3_SECRET; echo
read -rsp 'password for the backups: ' BB_REPO_PASSWORD; echo
export BB_S3_SECRET BB_REPO_PASSWORD
backup init --yes \
  --s3-endpoint https://s3.example.com --s3-bucket kid-laptop-backup --s3-key kid-laptop-backup \
  --ping-url https://hc-ping.com/<uuid> \
  --run-now
unset BB_S3_SECRET BB_REPO_PASSWORD
```

With `--yes` it fails instead of asking when something is missing.

`init` on a computer that is set up already keeps all that you don't change, also the
password. A new secret for the same key:

```
backup init --yes --s3-secret-file ./new-secret
```

## Watching them from afar

The computers of a family fail quietly: closed lids, dead Wi-Fi, a full disk. Each one
shows a notice after three days without a backup, but only to whoever sits there. To
hear of it yourself, give each a `--ping-url`:

- **healthchecks.io**: one check for each computer. Each success and each failure is
  reported, and you get a mail when a computer goes silent.
- **ntfy**: one topic. A success comes at low priority, a failure at high.

`--no-desktop-notify` turns the notices on the desktop off.

## Updating

```
curl -fsSL https://raw.githubusercontent.com/emil-jacero/bazzite-backup/main/install.sh | sudo bash
```

This replaces the program and leaves the settings alone. To stay on one version, put
its tag in place of `main`, and `BAZZITE_BACKUP_REF=<tag>` before `bash`.

## Snapper

`init` makes a snapper config named `root` for `/var/home` when there is none, without
hourly snapshots. Bazzite's `ujust configure-snapshots` uses the same one, so you can
turn hourly snapshots on later in btrfs-assistant.
