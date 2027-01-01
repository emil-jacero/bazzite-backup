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

test_a_timed_run_goes_on_when_the_check_of_the_store_is_switched_off() {
  set_up; timer_on; echo REACHABILITY_URL=skip >> /etc/bazzite-backup/config   # as config.example says it
  systemctl start bazzite-backup.service || true
  [[ -s /var/lib/bazzite-backup/last-success ]] || fail "no backup was made: $(systemctl show bazzite-backup.service -p Result)"
}

test_the_first_backup_leaves_a_fresh_home_to_its_owner() {
  set_up; back_up
  local who wrong
  for who in alice bob; do
    wrong=$(find /var/home/$who ! -user $who)
    [[ -z $wrong && -d /var/home/$who/.local/state/bazzite-backup ]] || fail "this in the home of $who is not theirs: $wrong"
  done
}
