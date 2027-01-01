# Get files back

Read this once before you need it. None of it overwrites a file that exists,
except where it says so.

## One file or folder

```
backup history ~/Documents/tax.ods     # which backups hold it
backup restore ~/Documents/tax.ods     # the newest of them
backup restore ~/Documents/tax.ods --from 1a2b3c4d
```

It comes back beside the original, as `tax.restored-<date of the backup>.ods`, with
its content, owner and rights. Files outside the homes work the same way, such as
`/etc/fstab`.

## When you don't know the name or the day

```
backup open
```

prints a folder that holds all backups, one folder for each, named by date and
time. Open it in your file manager, and copy out what you need. The homes are in
`run/bazzite-backup/home/` inside each backup. The terminal stays busy meanwhile:
press Ctrl-C in it to close the folder.

## A whole home, on a new computer

1. Install Bazzite from the same kind of image, and create the same user name.
2. Do steps 2 and 3 of the [setup guide](setup.md), with the **same** bucket and key,
   and the **same** password from your password manager. As the repository name,
   give the name of the old computer. `init` finds the backups there and leaves them
   as they are.
3. Bring the home back. **This overwrites files of the same name** in the new home,
   so do it before you work in it:

   ```
   backup restic restore latest:/run/bazzite-backup/home/alice --target /var/home/alice
   sudo chown -R alice:alice /var/home/alice
   ```

   Log out and in again.
4. Put the programs back, from the lists that each backup holds:

   ```
   cd ~/.local/state/bazzite-backup
   cut -f1 flatpaks-system.tsv | xargs -r flatpak install -y --system
   cut -f1 flatpaks-user.tsv   | xargs -r flatpak install -y --user
   jq -r '.deployments[0]["requested-packages"][]' rpm-ostree-status.json | xargs -r sudo rpm-ostree install
   brew bundle --file=Brewfile        # if you use Homebrew
   cat etc-config-diff.txt            # the files in /etc that you had changed
   ```

   A file in `/etc` comes back with `backup restore /etc/<name>`.
5. Restart, and then run `backup run`.

## A deleted backup

Within 30 days, the admin login of the storage can bring back what was deleted in
the bucket, by mistake or by somebody who took over the computer. This needs a
bucket as in step 1 of the [setup guide](setup.md), and [rclone](https://rclone.org).

It fetches the bucket as it was at a moment before the deletion, and puts that back.

1. Turn the timer off on the computer that is backed up:

   ```
   sudo systemctl stop bazzite-backup.timer
   ```

2. Do the next step **on another computer that you trust**, because it needs the admin
   login. It needs room for the whole bucket too. Put in a time before the deletion. It is
   in UTC, which the `Z` stands for: `date -u` shows the UTC time of now.

   ```
   export RCLONE_S3_PROVIDER=Other RCLONE_S3_ENDPOINT=https://s3.example.com
   export RCLONE_S3_ACCESS_KEY_ID=<admin name> RCLONE_S3_SECRET_ACCESS_KEY=<admin password>
   rclone copy --s3-version-at 2027-01-31T12:00:00Z --exclude 'locks/**' :s3:laptop-backup ./bucket-as-it-was
   rclone copy ./bucket-as-it-was :s3:laptop-backup
   ```

3. Back on the first computer, look whether the backups are there and whole, and turn the
   timer on again:

   ```
   backup history
   backup restic check
   sudo systemctl start bazzite-backup.timer
   ```

Then delete the folder `bucket-as-it-was`. When somebody had taken over the computer,
change its key in the storage before you turn the timer on.

## Is the backup good?

Once a week, after the cleanup, 2 % of the stored data is read and checked. To read
all of it, which fetches the whole backup:

```
backup restic check --read-data
```

Restore a real file every few months. A backup that has never been restored is only
a hope.
