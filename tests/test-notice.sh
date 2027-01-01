# shellcheck shell=bash disable=SC2086,SC2154
# The notice when no backup has succeeded for three days. systemd starts the daily look, as on the laptop

look() { : > /tmp/notices; systemctl start bazzite-backup-look.service || true; }
told() { grep -iE '^alice: .*backup' /tmp/notices; }
silent() { [[ ! -s /tmp/notices ]] || fail "$1, and a notice came: $(</tmp/notices)"; }

test_no_backup_for_three_days_gives_a_notice_also_away_from_the_store() {
  set_up; back_up; at_the_desktop; store_away
  days_pass 1; look; silent "the last success was yesterday"
  days_pass 1; look; silent "the last success was 2 days ago"
  days_pass 2; look; told || fail "the last success was 4 days ago, and alice got no notice"
}

test_a_backup_that_succeeds_ends_the_notices() {
  set_up; back_up; at_the_desktop
  days_pass 4; look; told || fail "the last success was 4 days ago, and alice got no notice"
  back_up; look; silent "the last success was a moment ago"
}

test_the_settings_say_after_how_many_days_the_notice_comes() {
  set_up; back_up; at_the_desktop; echo WARN_AFTER_DAYS=10 >> /etc/bazzite-backup/config
  days_pass 5; look; silent "the last success was 5 days ago, and 10 are set"
  days_pass 6; look; told || fail "the last success was 11 days ago, 10 are set, and alice got no notice"
}

test_a_laptop_that_never_made_a_backup_gets_the_notice_too() {
  init_s3 laptop || fail "init ended with $?"
  at_the_desktop; look; silent "init was a moment ago"
  days_pass 4; find /etc/bazzite-backup -type f -exec touch -d '-4 days' {} +
  look; told || fail "init was 4 days ago, no backup was ever made, and alice got no notice"
}

test_init_turns_on_the_daily_look() {
  init_s3 laptop || fail "init ended with $?"
  systemctl is-enabled -q bazzite-backup-look.timer || fail "the look does not come with the next start"
  systemctl is-active -q bazzite-backup-look.timer || fail "the look is not running"
  local next; next=$(systemctl show bazzite-backup-look.timer -p NextElapseUSecRealtime --value)
  (( $(date -d "$next" +%s) - $(date +%s) <= 90000 )) || fail "the next look is only $next"
}

test_a_single_skipped_run_is_silent() {
  set_up; back_up; timer_on; at_the_desktop; store_away
  local before; before=$(</var/lib/bazzite-backup/last-success)
  systemctl start bazzite-backup.service || true
  [[ $(systemctl show bazzite-backup.service -p Result --value) == exec-condition ]] || fail "the run was not skipped: $(systemctl show bazzite-backup.service -p Result)"
  sleep 1; silent "the store could not be reached once"
  [[ ! -e /var/lib/bazzite-backup/last-failure && $(</var/lib/bazzite-backup/last-success) == "$before" ]] || fail "the skipped run was noted as a success or a failure"
}

test_the_notice_waits_until_somebody_is_there_and_comes_once_a_day() {
  set_up; back_up; days_pass 4
  look; silent "nobody is logged in"
  at_the_desktop; look; told || fail "alice logged in later, and got no notice"
  look; silent "alice was told a moment ago"
  days_pass 1; look; told || fail "a day later there is still no backup, and alice got no notice"
}
