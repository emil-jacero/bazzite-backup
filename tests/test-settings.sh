# shellcheck shell=bash disable=SC2086,SC2154
# settings, and the schedule as systemd has it

USUAL='*-*-* 00,12:00:00'   # the schedule when none is set
runs_at() { [[ $(times) == "$1" ]] || fail "systemd has the schedule '$(times)', and not '$1'"; }

test_settings_makes_the_new_schedule_count() {
  set_up; timer_on
  settings_to "SCHEDULE='*-*-* 03:15'" || fail "settings ended with $?"
  [[ -e /tmp/edited ]] || fail "no editor was opened"
  runs_at '*-*-* 03:15:00'
  local next; next=$(date -d "$(next_run)" +%H%M)   # the timer adds up to 30 minutes
  (( 10#$next >= 315 && 10#$next <= 345 )) || fail "the next run is $(next_run)"
  settings_to 'SCHEDULE=Sun' || fail "the second time, settings ended with $?"
  runs_at 'Sun *-*-* 00:00:00'
  settings_to SCHEDULE || fail "with the line taken out, settings ended with $?"
  runs_at "$USUAL"
}

test_settings_says_no_to_a_wrong_value_and_the_old_ones_go_on() {
  set_up; two_years; timer_on
  settings_to "SCHEDULE='*-*-* 03:15'" KEEP_DAILY=3 KEEP_WEEKLY=0 KEEP_MONTHLY=5 || fail "settings ended with $?"
  local before wrong out
  for wrong in SCHEDULE=whenever "SCHEDULE='*-*-* 25:00'" "SCHEDULE='2020-01-01 03:00'" 'SCHEDULE=*-*-* 04:15' 'SCHEDULE="daily' KEEP_DAILY=many WARN_AFTER_DAYS=soon; do
    if out=$(settings_to "$wrong"); then fail "$wrong went well: $out"; fi
    [[ -e /tmp/edited ]] || fail "no editor was opened"
    [[ $out == *"${wrong%%=*}"* || $wrong == *'"'* ]] || fail "it does not say that ${wrong%%=*} is wrong: $out"
    systemctl daemon-reload; runs_at '*-*-* 03:15:00'
  done
  if out=$(settings_to KEEP_DAILY=0 KEEP_WEEKLY=0 KEEP_MONTHLY=0); then fail "numbers that keep nothing went well: $out"; fi
  [[ $out == *KEEP_* ]] || fail "it does not say that the KEEP numbers are wrong: $out"
  before=$(of_host laptop)
  quiet $BB run
  left_as "$before" 3 0 5
}

test_settings_without_a_change_changes_nothing() {
  set_up; timer_on
  local before; before=$(stat -c '%a %U:%G' /etc/bazzite-backup/config; cat /etc/bazzite-backup/config)
  settings_to || fail "settings ended with $?"
  [[ -e /tmp/edited ]] || fail "no editor was opened"
  [[ $(stat -c '%a %U:%G' /etc/bazzite-backup/config; cat /etc/bazzite-backup/config) == "$before" ]] || fail "the file is not as it was"
  runs_at "$USUAL"
}

test_settings_does_not_turn_on_a_timer_that_was_off() {
  set_up
  settings_to "SCHEDULE='*-*-* 03:15'" || fail "settings ended with $?"
  ! systemctl is-active -q bazzite-backup.timer || fail "the timer was off, and runs now"
  ! systemctl is-enabled -q bazzite-backup.timer || fail "the timer was off, and comes with the next start"
  timer_on; runs_at '*-*-* 03:15:00'
}

test_settings_asks_for_root_by_itself_and_lets_nobody_else_in() {
  set_up; timer_on
  # alice may use sudo, and bob may not
  if as bob env EDITOR=true VISUAL=true $BB settings; then fail "bob got in"; fi
  WHO=alice settings_to SCHEDULE=Sun || fail "settings by alice ended with $?"
  [[ -e /tmp/edited ]] || fail "the editor of alice was not opened"
  runs_at 'Sun *-*-* 00:00:00'
}

test_settings_before_init_says_what_to_do() {
  local out
  if out=$(settings_to SCHEDULE=Sun); then fail "it went well, and nothing is set up: $out"; fi
  [[ $out == *init* ]] || fail "it does not name init: $out"
  [[ ! -e /etc/bazzite-backup/config ]] || fail "it made a settings file without a repository"
}

test_init_writes_the_settings_that_a_person_may_want_to_change() {
  init_s3 laptop || fail "init ended with $?"
  local key
  for key in SCHEDULE KEEP_DAILY KEEP_WEEKLY KEEP_MONTHLY WARN_AFTER_DAYS; do
    grep -qE "^#? ?$key=" /etc/bazzite-backup/config || fail "whoever opens the settings does not see $key"
  done
  runs_at "$USUAL"
}

test_init_a_second_time_keeps_the_schedule_and_the_days_of_the_notice() {
  init_s3 laptop || fail "the first init ended with $?"
  settings_to "SCHEDULE='*-*-* 03:15'" WARN_AFTER_DAYS=10 || fail "settings ended with $?"
  timeout 120 $BB init --yes </dev/null || fail "the second init ended with $?"
  runs_at '*-*-* 03:15:00'
  # shellcheck disable=SC1091  # made by the test
  [[ $(source /etc/bazzite-backup/config; echo "$SCHEDULE $WARN_AFTER_DAYS") == "*-*-* 03:15 10" ]] || fail "what was set is gone from the file"
}
