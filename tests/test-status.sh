# shellcheck shell=bash disable=SC2086,SC2154
# status: last success, next run, how many backups, and what is wrong

says() { timeout 60 $BB status 2>&1 </dev/null || true; }
# Lines that tell of something wrong. "nothing is wrong" is none
wrong() { grep -vi nothing | grep -iE 'fail|warn|wrong|too old|overdue|[0-9]+ days|does not answer|not be reached|unreachable'; }

test_status_shows_the_last_success_the_next_run_and_how_many_backups() {
  set_up; timer_on
  for _ in 1 2 3 4 5; do back_up; done
  local out last next; out=$(says); last=$(</var/lib/bazzite-backup/last-success); next=$(next_run)
  [[ $out == *"${last:0:10}"*"${last:11:5}"* ]] || fail "the last success $last is missing in: $out"
  [[ $out =~ $(date -d "$next" +%F).*$(date -d "$next" +%H:%M) ]] || fail "the next run $next is missing in: $out"
  grep -qiE 'backups?\b.*\b5\b|\b5 backups' <<<"$out" || fail "it does not say that there are 5 backups: $out"
  ! wrong <<<"$out" || fail "all is well, and it says that something is wrong"
}

test_status_says_when_the_timer_is_off() {
  set_up; back_up
  local out; out=$(says)
  grep -iE '(next|timer|schedule|automatic).*\b(off|never|none|not|no|disabled|inactive)\b|\bno next\b' <<<"$out" || fail "no backup will come by itself, and it does not say so: $out"
}

test_status_says_when_the_last_success_is_too_long_ago() {
  set_up; back_up; timer_on
  days_pass 2; ! says | wrong || fail "the last success was 2 days ago, and it says that something is wrong"
  days_pass 2; says | wrong || fail "the last success was 4 days ago, and it does not say that this is wrong: $(says)"
}

test_status_says_soon_when_the_store_cannot_be_reached() {
  set_up; back_up; timer_on; store_away
  local out code=0 last; last=$(</var/lib/bazzite-backup/last-success)
  out=$(timeout 60 $BB status 2>&1 </dev/null) || code=$?
  (( code != 124 )) || fail "it was not done after a minute: $out"
  [[ $out == *"${last:0:10}"* ]] || fail "the last success is missing, and the laptop knows it: $out"
  wrong <<<"$out" || fail "it does not say that the store does not answer: $out"
}
