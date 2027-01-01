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

# A laptop that was never set up, two homes with nothing of ours, two empty buckets
reset() {
  local b
  rm -rf /etc/bazzite-backup/{config,secrets,repo-password,old-restic-server} /var/lib/bazzite-backup /var/cache/bazzite-backup /etc/made-up*
  find /var/home/alice /var/home/bob -mindepth 1 -delete
  for b in laptop second; do store delete ":s3:$b" --rmdirs; done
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

# init with the values of a bucket, and no question. More options can follow
init_s3() { # bucket
  local b=$1; shift
  BB_S3_SECRET=throwaway-key-of-$b BB_REPO_PASSWORD=$REPO_PASSWORD \
    timeout 120 $BB init --yes --s3-endpoint "$STORE" --s3-bucket "$b" --s3-key "$b" "$@" </dev/null
}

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
