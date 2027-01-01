# Setup guide

From nothing to a working backup and a restored file. Plan for half an hour, and
then some hours in which the first backup runs by itself.

What you need:

- a computer with Bazzite or another Fedora Atomic desktop, and your `sudo` password,
- S3 storage that the computer can reach, and its admin login,
- a password manager.

Three names are used below. Put your own in their place:

| Here | What it is |
|---|---|
| `https://s3.example.com` | the address of the storage |
| `laptop-backup` | the bucket, and the name of its key |
| `alice` | your user name on the computer |

## 1. Make a bucket and a key

Each computer gets a bucket and a key of its own. The bucket needs three things:

- **Versions are on.** What is deleted or overwritten stays as an old version.
- **Old versions go after 30 days.** Else the bucket only grows.
- **The key may read, write and delete files, but not delete old versions.** So
  somebody who takes over the computer cannot destroy the backups for good: for
  30 days the admin login [brings them back](restore.md#a-deleted-backup).

Most storage has a page for all of this. For [RustFS](https://rustfs.com) it also
goes with its command `rc`, on any computer that has it. Make up a long secret
for the key first, and keep it for step 3.

```
rc alias set store https://s3.example.com <admin name> <admin password>

cat > rule.json <<'X'
{"rules":[{"id":"old-versions","status":"Enabled","prefix":"","noncurrentVersionExpiration":{"noncurrentDays":30},"expiredObjectDeleteMarker":true}]}
X
cat > policy.json <<'X'
{"Version":"2012-10-17","Statement":[
 {"Effect":"Allow","Resource":["arn:aws:s3:::laptop-backup"],"Action":["s3:ListBucket","s3:GetBucketLocation","s3:ListBucketMultipartUploads"]},
 {"Effect":"Allow","Resource":["arn:aws:s3:::laptop-backup/*"],"Action":["s3:GetObject","s3:PutObject","s3:DeleteObject","s3:AbortMultipartUpload","s3:ListMultipartUploadParts"]}]}
X

rc bucket create store/laptop-backup --with-versioning
rc bucket lifecycle rule import store/laptop-backup rule.json
rc admin policy create store laptop-backup policy.json
rc admin user add store laptop-backup <the secret of the key>
rc admin policy attach store laptop-backup --user laptop-backup
```

Look whether it is all there:

```
rc bucket version info store/laptop-backup
rc bucket lifecycle rule list store/laptop-backup
rc admin user info store laptop-backup
```

## 2. Install the program

On the computer that is to be backed up:

```
git clone https://github.com/emil-jacero/bazzite-backup
cd bazzite-backup
sudo ./install.sh
```

The command is called `backup`, and also `bazzite-backup`. It asks for your `sudo`
password by itself when it needs it.

## 3. Connect it to the bucket

```
backup init --s3-endpoint https://s3.example.com --s3-bucket laptop-backup --s3-key laptop-backup
```

Add `--s3-region <region>` when your storage has regions, as AWS does. You are
asked for three things:

1. **The repository name.** Press Enter to take the name of the computer.
2. **The secret of the key,** from step 1.
3. **A new password for the backups,** twice, with at least 12 characters. The program
   calls it the repository password. See step 4.

Key, bucket and password are tried before anything is written. When something is
refused, nothing has changed, and you can start `init` again. A key that was made
only now can need up to five minutes until the storage knows it.

## 4. Keep the password

**Put the password for the backups into your password manager now.** Everything is
encrypted with it on your computer, before it is sent. Nobody can read a backup
without it: not the storage, and not you after a broken disk.

Keep it only there. Don't put it on the server that holds the backups, and not
into a repository with settings, not even an encrypted one. Nothing but your own
computer ever needs it.

## 5. Make the first backup

```
backup run
```

The first one sends everything and can take hours. You can also leave it to the
schedule. If it is cut off, the next one goes on with what was already sent.

Then look whether all is well:

```
backup status
```

It shows the last success, the next run and the number of backups, and the last
line says `nothing is wrong`.

## 6. Get a file back

Do this once now, so that you know it works. Take any file of yours:

```
backup history ~/Documents/letter.odt
backup restore ~/Documents/letter.odt
```

The first command lists the backups that hold the file. The second one puts it
beside the original, as `letter.restored-<date of the backup>.odt`. Nothing that
exists is overwritten. Compare the two:

```
cmp ~/Documents/letter.odt ~/Documents/letter.restored-*.odt && echo the same
```

Delete the restored one when you are done. When the original is gone, rename the
restored one to the old name. **The setup is finished.**

## 7. Change the schedule, and how long backups stay

The computer now backs itself up at 00:00 and 12:00, when it is on its charger and
the storage answers. A time that it slept through is caught up. Once a week old
backups are deleted, and 14 daily, 8 weekly and 12 monthly ones stay.

```
backup settings
```

opens the settings in your editor and applies them when you close it. That is the editor
that `EDITOR` names, and else `nano`. A backup starts up to 30 minutes after its time.
Each setting is
explained in [configuration.md](configuration.md).

When no backup has succeeded for three days, you get a notice on the desktop.

## Coming from version 0.1.0 and its restic server

Install this version and go through steps 1 to 6. When `init` finds the settings
for the old server, it keeps them, the login and the password in
`/etc/bazzite-backup/old-restic-server/`, where only root can read them.

- **The password stays the same** for the new backups, so `init` does not ask for one.
- **The new history starts empty.** The old backups stay on the old server, and
  nothing there is touched.
- **The way back:** turn the timer off, install version 0.1.0, and copy the three
  files from that folder back to `/etc/bazzite-backup/`:

  ```
  sudo systemctl disable --now bazzite-backup.timer bazzite-backup-look.timer
  curl -fsSL https://raw.githubusercontent.com/emil-jacero/bazzite-backup/v0.1.0/install.sh | sudo BAZZITE_BACKUP_REF=v0.1.0 bash
  sudo cp -p /etc/bazzite-backup/old-restic-server/{config,secrets,repo-password} /etc/bazzite-backup/
  sudo systemctl enable --now bazzite-backup.timer
  ```
