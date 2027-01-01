# shellcheck shell=bash disable=SC2034,SC2086,SC2154
# What the tests share. Runs only in the made-up laptop, as root.
BB=bazzite-backup
A=/var/home/alice
STORE=http://store:9000
REPO_PASSWORD="correct horse battery staple"
DATE='[0-9]{4}-[0-9]{2}-[0-9]{2}'

fail() { echo "why: $*"; exit 1; }

# The store as its admin sees it
store() {
  RCLONE_S3_ACCESS_KEY_ID=admin RCLONE_S3_SECRET_ACCESS_KEY=throwaway-admin \
    rclone --config /dev/null --s3-provider Other --s3-endpoint "$STORE" --s3-no-check-bucket --log-level ERROR "$@"
}

# A laptop where install.sh has just run and nothing was set up, two homes with nothing of ours, two empty buckets
reset() {
  local b
  pkill -9 -x restic || true
  while read -r b; do umount -l "$b"; done < <(opened)
  systemctl disable --now bazzite-backup.timer bazzite-backup-look.timer >/dev/null 2>&1 || true
  systemctl stop bazzite-backup.service >/dev/null 2>&1 || true
  rm -rf /etc/systemd/system/bazzite-backup* /var/lib/systemd/timers/stamp-bazzite-backup* /usr/local/bin/{backup,made-up-editor}
  quiet /src/install.sh
  systemctl reset-failed
  while mountpoint -q /run/bazzite-backup/home; do umount /run/bazzite-backup/home; done   # a run that was killed leaves it
  rm -rf /etc/bazzite-backup/{config,secrets,repo-password,old-restic-server} /var/lib/bazzite-backup /var/cache/bazzite-backup /etc/made-up*
  find /var/home/alice /var/home/bob -mindepth 1 -delete
  for b in laptop second; do store delete ":s3:$b" --rmdirs; store backend cleanup-hidden ":s3:$b"; done
  rm -rf /run/user/1001 /tmp/notices /usr/local/bin/{loginctl,notify-send}
}

# Settings as init leaves them, so that what comes after init is tested for itself
set_up() {
  ( umask 077
    printf 'RESTIC_REPOSITORY=s3:%s/laptop/laptop\nSNAPPER_CONFIG=none\n' "$STORE" > /etc/bazzite-backup/config
    printf 'AWS_ACCESS_KEY_ID=laptop\nAWS_SECRET_ACCESS_KEY=throwaway-key-of-laptop\n' > /etc/bazzite-backup/secrets
    echo "$REPO_PASSWORD" > /etc/bazzite-backup/repo-password )
  install -m 0644 /src/config/excludes.example /etc/bazzite-backup/excludes
  quiet $BB restic init
}

# A laptop that version 0.1.0 set up for the restic server, with a password of its own. A copy of it all lies in /tmp/old
OLD=/etc/bazzite-backup/old-restic-server
OLD_PASSWORD="an older horse in the barn"
set_up_old() {
  printf '%s\n' '# bazzite-backup configuration - see /usr/local/share/bazzite-backup/config.example for every key' BACKEND=rest \
    RESTIC_REPOSITORY=rest:http://192.0.2.1:30248/alice/laptop HOME_ROOT=/var/home 'BACKUP_USERS="alice"' 'EXTRA_PATHS="/etc /opt"' \
    SNAPPER_CONFIG=auto PING_URL= NOTIFY_DESKTOP=false > /etc/bazzite-backup/config
  ( umask 077
    printf 'RESTIC_REST_USERNAME=alice\nRESTIC_REST_PASSWORD=%s\n' "${1:-login-of-the-old-server}" > /etc/bazzite-backup/secrets
    echo "$OLD_PASSWORD" > /etc/bazzite-backup/repo-password )
  chmod 0644 /etc/bazzite-backup/config
  rm -rf /tmp/old; mkdir /tmp/old; cp -p /etc/bazzite-backup/{config,secrets,repo-password} /tmp/old/
}

# init with the values of a bucket, and no question. More options can follow
init_s3() { # bucket
  local b=$1; shift
  BB_S3_SECRET=throwaway-key-of-$b BB_REPO_PASSWORD=$REPO_PASSWORD \
    timeout 120 $BB init --yes --s3-endpoint "$STORE" --s3-bucket "$b" --s3-key "$b" "$@" </dev/null
}

# The folders in which backups are shown just now
opened() { awk '$1 ~ /^restic/ && $3 ~ /^fuse/ {print $2}' /proc/mounts; }

# Says nothing when it goes well, and all when it does not
quiet() { local out; out=$(timeout 180 "$@" </dev/null 2>&1) || fail "'$*' ended with $?: $out"; }

ids() { $BB restic snapshots --json | jq -r 'sort_by(.time)[].short_id'; }
back_up() { quiet $BB run; ID=$(ids | tail -n 1); }   # ID is the backup that was just made

as() { local who=$1; shift; (cd / && timeout 180 runuser -u "$who" -- "$@" </dev/null); }

put() { # path text [owner] [mode]
  runuser -u alice -- mkdir -p "$(dirname "$1")" 2>/dev/null || mkdir -p "$(dirname "$1")"
  printf '%s\n' "$2" > "$1"; chown "${3:-alice:alice}" "$1"; chmod "${4:-0644}" "$1"
}

holds() { [[ -f $1 ]] || fail "$1 is not there"; [[ $(<"$1") == "$2" ]] || fail "$1 holds '$(<"$1")', and not '$2'"; }

# Types an answer at a terminal, and shows what stands on the screen
answer() { # text, then the command
  local text=$1; shift; rm -f /tmp/answered
  timeout 120 script -qec "$(printf '%q ' "$@"); code=\$?; touch /tmp/answered; exit \$code" /dev/null \
    < <(exec 2>/dev/null; sleep 1; echo "$text"; for _ in $(seq 600); do [[ ! -e /tmp/answered ]] || break; sleep 0.2; done)
}

# What the script noted about earlier runs, moved back by some days. It takes dates and seconds, whatever the files are called
days_pass() { # days
  local f text
  while read -r f; do
    text=$(<"$f")
    if [[ $text =~ ^[0-9]{9,}$ ]]; then echo $((text - $1 * 86400)) > "$f"
    elif [[ -n $text ]] && date -d "$text" >/dev/null 2>&1; then date -Is -d "@$(( $(date -d "$text" +%s) - $1 * 86400 ))" > "$f"; fi
    touch -d "-$1 days" "$f"
  done < <(find /var/lib/bazzite-backup -type f)
}

# alice sits at the desktop. What she is told lies in /tmp/notices
at_the_desktop() {
  printf '#!/bin/sh\necho "1 1001 alice seat0 tty2"\n' > /usr/local/bin/loginctl
  # shellcheck disable=SC2016  # expanded when it is called
  printf '#!/bin/sh\necho "$(id -un): $*" >> /tmp/notices\n' > /usr/local/bin/notify-send
  chmod 0755 /usr/local/bin/{loginctl,notify-send}; install -m 0666 /dev/null /tmp/notices
  install -d -o alice /run/user/1001
  socat UNIX-LISTEN:/run/user/1001/bus,fork /dev/null >/dev/null 2>&1 & BUS=$!
  for _ in $(seq 50); do [[ ! -S /run/user/1001/bus ]] || break; sleep 0.1; done
  trap 'kill "$BUS" 2>/dev/null || true' EXIT
}

# Opens the settings as a person does, at a terminal with an editor, and changes some lines: KEY=value sets it, KEY alone takes it out.
# The answer to whatever it asks is no. WHO=alice does it as alice
settings_to() { # changes
  cat > /usr/local/bin/made-up-editor <<'X'
#!/usr/bin/bash
f=${!#}; touch /tmp/edited
while IFS= read -r line; do
  [[ -n $line ]] || continue
  sed -i -E "/^#? ?${line%%=*}=/d" "$f"
  [[ $line != *=* ]] || printf '%s\n' "$line" >> "$f"
done < /tmp/changes
X
  chmod 0755 /usr/local/bin/made-up-editor; rm -f /tmp/edited; printf '%s\n' "$@" > /tmp/changes
  answer no runuser -u "${WHO:-root}" -- env EDITOR=made-up-editor VISUAL=made-up-editor $BB settings
}

timer_on() { quiet systemctl enable --now bazzite-backup.timer; }
# What systemd itself says about the timer: all its times, and the next run
times() { systemctl show bazzite-backup.timer -p TimersCalendar --value | sed -n 's/.*OnCalendar=\(.*\) ; next_elapse.*/\1/p'; }
next_run() { systemctl show bazzite-backup.timer -p NextElapseUSecRealtime --value; }

# The store cannot be reached any more, as away from home
store_away() { sed -i 's#store:9000#store:9#' /etc/bazzite-backup/config; }

# The one file or folder that restore put beside the original
restored() { # folder, name before the date, ending
  local found=()
  mapfile -t found < <(find "$1" -mindepth 1 -maxdepth 1 -name '*restored-*')
  (( ${#found[@]} == 1 )) || fail "one restored thing was expected in $1, and there are ${#found[@]}: ${found[*]}"
  [[ ${found[0]} == "$1/$2.restored-"*"$3" && ${found[0]} =~ \.restored-$DATE ]] || fail "${found[0]} is not called $2.restored-<date>$3"
  echo "${found[0]}"
}
none_restored() { local found; found=$(find /var/home /etc -name '*restored-*'); [[ -z $found ]] || fail "something was written: $found"; }

# Kind, rights, owner, group, length, target and lists of rights of all that is in a folder, and then every content
picture() { (cd "$1" && find . -printf '%P %y %m %U %G %l\n' | sort && find . ! -type l -print0 | sort -z | xargs -0r getfacl -n -p && find . -type f -print0 | sort -z | xargs -0r sha256sum); }

# The named backups are in the text, and no other
shows_only() { # text, then ids
  local text=$1 id; shift
  for id in "$@"; do [[ $text == *"$id"* ]] || fail "the backup $id is missing in: $text"; done
  for id in $(ids); do [[ " $* " == *" $id "* || $text != *"$id"* ]] || fail "the backup $id does not hold it, and is shown in: $text"; done
}

# Backups over two years, as the script makes them: two a day for 20 days, then every third day, then every tenth. The oldest holds a
# film of 8 MB that no other has. Another computer has backups of 40 days in the same place. None is of today.
two_years() {
  local here=/tmp/two-years d hour
  if [[ ! -e $here/done ]]; then
    rm -rf "$here"; mkdir -p "$here/home/Documents"
    # shellcheck disable=SC2016  # expanded by the inner bash
    (
      export RESTIC_REPOSITORY=$here/repo RESTIC_PASSWORD=$REPO_PASSWORD RESTIC_CACHE_DIR=$here/cache
      cd "$here/home"; echo 2025 > Documents/tax.ods
      restic init
      head -c 8M /dev/urandom > film; restic backup --host laptop --tag bazzite-backup --time "$(date +%F -d '-730 days') 12:00:00" .; rm film
      { for d in $(seq 1 20); do for hour in 08 20; do echo laptop "$(date +%F -d "-$d days") $hour:00:00"; done; done
        for d in $(seq 23 3 100) $(seq 110 10 720); do echo laptop "$(date +%F -d "-$d days") 12:00:00"; done
        for d in $(seq 1 40); do echo desktop "$(date +%F -d "-$d days") 12:00:00"; done
      } | xargs -P 8 -L 1 bash -c 'restic backup --quiet --host "$1" --tag bazzite-backup --time "$2 $3" .' _
    ) > "$here/out" 2>&1 || fail "the made-up backups could not be made: $(tail -n 5 "$here/out")"
    touch "$here/done"
  fi
  store purge :s3:laptop/laptop   # in place of the empty one of set_up, whose key opens only that one
  store copy "$here/repo" :s3:laptop/laptop
}

# Every backup that is left comes back whole, and all data in the bucket is good
all_come_back() {
  rm -rf /tmp/back; mkdir /tmp/back
  # shellcheck disable=SC2016  # expanded by the inner bash
  ids | xargs -r -P 6 -n 1 bash -c 'bazzite-backup restic restore "$1" --target "/tmp/back/$1" >/dev/null 2>"/tmp/back/$1.err"' _ ||
    fail "a backup could not be restored: $(cat /tmp/back/*.err | head -n 5)"
  local id n=0
  for id in $(ids); do
    if [[ -e /tmp/back/$id/Documents/tax.ods ]]; then holds "/tmp/back/$id/Documents/tax.ods" 2025
    elif [[ -d /tmp/back/$id/run ]]; then [[ $(<"/tmp/back/$id/run/bazzite-backup/home/alice/letter.txt") == dear* ]] || fail "the letter in the backup $id is not as it was"
    else [[ -f /tmp/back/$id/etc/hostname ]] || fail "nothing came back from the backup $id"; fi
    n=$((n+1))
  done
  (( n > 0 )) || fail "there is no backup to restore"
  quiet $BB restic check --read-data
  rm -rf /tmp/back; echo "restored and compared: $n backups"
}

of_host() { $BB restic snapshots --host "$1" --json | jq -r 'sort_by(.time)[] | "\(.short_id) \(.time)"'; }

# Reads "id time", the oldest first, and gives the ids that the numbers keep: the last backup of each of the newest days, weeks and months
kept_by() { # daily weekly monthly
  local id time d w m; local -A days=() weeks=() months=()
  tac | while read -r id time; do
    d=${time:0:10}; w=$(date -d "$d" +%G-%V); m=${time:0:7}; local keep=""
    if [[ -z ${days[$d]:-} ]] && (( ${#days[@]} < $1 )); then days[$d]=1; keep=1; fi
    if [[ -z ${weeks[$w]:-} ]] && (( ${#weeks[@]} < $2 )); then weeks[$w]=1; keep=1; fi
    if [[ -z ${months[$m]:-} ]] && (( ${#months[@]} < $3 )); then months[$m]=1; keep=1; fi
    [[ -z $keep ]] || echo "$id"
  done | sort
}

# After a run: of the backups from before it and the new one, those are left that the numbers keep, and no other
left_as() { # backups from before the run, then daily weekly monthly
  local before=$1 after new; shift
  after=$(of_host laptop); new=$(grep -vxFf <(echo "$before") <<<"$after") || fail "the run made no backup"
  (( $(wc -l <<<"$new") == 1 )) || fail "one new backup was expected: $new"
  diff <(printf '%s\n%s\n' "$before" "$new" | kept_by "$@") <(cut -d' ' -f1 <<<"$after" | sort) >/tmp/differs ||
    fail "$(wc -l <<<"$before") backups and a new one, and now $(wc -l <<<"$after"). Kept wrongly (>) or gone wrongly (<): $(grep '^[<>]' /tmp/differs | head -n 5 | tr '\n' ' ')"
}
