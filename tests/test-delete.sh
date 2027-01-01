# shellcheck shell=bash disable=SC2086,SC2154
# delete <backup>

three_backups() { # ONE, TWO and THREE, each with another letter
  set_up
  put $A/letter.txt "one"; back_up; ONE=$ID
  echo two > $A/letter.txt; back_up; TWO=$ID
  echo three > $A/letter.txt; back_up; THREE=$ID
}
there_are() { [[ $(ids | tr '\n' ' ') == "$* " ]] || fail "the backups $* were expected, and there are: $(ids | tr '\n' ' ')"; }

test_delete_shows_the_backup_asks_and_deletes_only_that_one() {
  three_backups
  local out day; day=$($BB restic snapshots "$TWO" --json | jq -r '.[0].time[0:10]')
  out=$(answer yes $BB delete "$TWO") || fail "delete ended with $?: $out"
  [[ $out == *"$TWO"* && $out == *"$day"* ]] || fail "it does not show which backup of which day it deletes: $out"
  there_are "$ONE" "$THREE"
  rm $A/letter.txt
  quiet $BB restore $A/letter.txt --from "$ONE"; local f; f=$(restored $A letter .txt); holds "$f" one; rm "$f"
  quiet $BB restore $A/letter.txt; holds "$(restored $A letter .txt)" three
}

test_delete_deletes_nothing_without_a_yes() {
  three_backups
  local word out
  for word in no ""; do
    out=$(answer "$word" $BB delete "$TWO") || true
    [[ $out == *"$TWO"* ]] || fail "it does not show the backup: $out"
    there_are "$ONE" "$TWO" "$THREE"
  done
  timeout 60 $BB delete "$TWO" </dev/null || true   # nobody is there to ask
  there_are "$ONE" "$TWO" "$THREE"
}

test_delete_says_no_to_a_backup_that_is_not_there_or_not_clear() {
  set_up; two_years
  local before which out; before=$(ids | sort)
  [[ -n $before ]] || fail "there are no backups"
  # two backups begin with this sign, so it does not say which
  which=$(cut -c1 <<<"$before" | sort | uniq -d | head -n 1)
  for which in 00000000 "$which" ""; do
    if out=$(answer yes $BB delete "$which"); then fail "delete '$which' went well: $out"; fi
    [[ $(ids | sort) == "$before" ]] || fail "delete '$which' has deleted something: $out"
    [[ -z $which || $out == *" $which"* ]] || fail "it does not name the backup $which: $out"
  done
  if out=$(answer yes $BB delete); then fail "delete without a backup went well: $out"; fi
  [[ $(ids | sort) == "$before" ]] || fail "delete without a backup has deleted something: $out"
}

test_delete_asks_for_root_by_itself_and_lets_nobody_else_in() {
  three_backups
  # alice may use sudo, and bob may not
  if as bob $BB delete "$TWO"; then fail "bob got in"; fi
  there_are "$ONE" "$TWO" "$THREE"
  answer yes runuser -u alice -- $BB delete "$TWO" || fail "delete by alice ended with $?"
  there_are "$ONE" "$THREE"
}

test_a_deleted_backup_can_be_brought_back_with_the_admin_login() {
  set_up
  head -c 8M /dev/urandom > $A/film; local sum; sum=$(sha256sum < $A/film); back_up; local one=$ID
  rm $A/film; put $A/letter.txt "dear bank"; back_up
  sleep 1; local moment; moment=$(date -u +%FT%T.%NZ); sleep 1
  answer yes $BB delete "$one" || fail "delete ended with $?"
  there_are "$ID"
  days_pass 8; quiet $BB run   # and the cleanup after it takes the data away too
  (( $(store size --json :s3:laptop | jq .bytes) < 8000000 )) || fail "the film still takes its room in the bucket"
  # the admin login puts back what the bucket held then
  rm -rf /tmp/then; store copy --s3-version-at "$moment" :s3:laptop /tmp/then; rm -rf /tmp/then/laptop/locks
  store copy /tmp/then :s3:laptop
  [[ $(ids) == *"$one"* ]] || fail "the backup did not come back"
  quiet $BB restic check
  quiet $BB restore $A/film --from "$one"
  [[ $(sha256sum < "$(restored $A film "")") == "$sum" ]] || fail "the film is not as it was"
}
