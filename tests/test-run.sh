# shellcheck shell=bash disable=SC2086,SC2154
# run. This worked before S3 was the only way, and must go on working

test_run_takes_all_homes_and_etc_and_leaves_out_the_caches() {
  set_up
  put $A/letter.txt "dear bank"; put $A/.cache/thing "left out"; put /var/home/bob/song.txt "la la" bob:bob; put /etc/made-up.conf "x=1" root:root
  quiet $BB run
  local all; all=$($BB restic ls latest)
  for f in /run/bazzite-backup/home/alice/letter.txt /run/bazzite-backup/home/bob/song.txt /etc/made-up.conf; do
    grep -qxF "$f" <<<"$all" || fail "$f is not in the backup"
  done
  ! grep -q '/\.cache/thing' <<<"$all" || fail "the cache is in the backup"
  [[ -s /var/lib/bazzite-backup/last-success ]] || fail "the time of the success was not kept"
}

test_run_fails_aloud_when_the_password_is_wrong() {
  set_up
  echo "another password" > /etc/bazzite-backup/repo-password
  if timeout 180 $BB run </dev/null; then fail "run says that all is well"; fi
  [[ ! -e /var/lib/bazzite-backup/last-success ]] || fail "a success was noted"
}
