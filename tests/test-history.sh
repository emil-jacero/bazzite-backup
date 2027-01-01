# shellcheck shell=bash disable=SC2086,SC2154
# history [path]

test_history_lists_all_backups() {
  set_up; back_up; local one=$ID; back_up
  shows_only "$($BB history)" "$one" "$ID"
}

test_history_of_a_file_lists_only_the_backups_that_hold_it() {
  set_up
  put $A/Archive/tax.ods "another file of that name"; back_up
  put $A/Documents/tax.ods "2025"; back_up; local two=$ID
  echo 2026 > $A/Documents/tax.ods; back_up; local three=$ID
  rm $A/Documents/tax.ods; back_up
  shows_only "$($BB history $A/Documents/tax.ods)" "$two" "$three"
  shows_only "$($BB history /home/alice/Documents/tax.ods)" "$two" "$three"
}

test_history_of_a_folder_lists_only_the_backups_that_hold_it() {
  set_up; back_up
  put $A/Pictures/summer/a.jpg "a"; back_up; local two=$ID
  rm -r $A/Pictures; back_up
  shows_only "$($BB history $A/Pictures/summer)" "$two"
  shows_only "$($BB history $A/Pictures/summer/)" "$two"
}

test_history_takes_a_path_in_etc_as_it_is() {
  set_up; back_up
  put /etc/made-up.conf "x=1" root:root; back_up
  shows_only "$($BB history /etc/made-up.conf)" "$ID"
}

test_history_reads_a_name_as_it_stands_and_not_as_a_pattern() {
  set_up
  put "$A/scan 1.pdf" "the one that a pattern would find"; back_up
  put "$A/scan [1].pdf" "the one with brackets"; back_up
  shows_only "$($BB history "$A/scan [1].pdf")" "$ID"
}

test_history_says_when_no_backup_holds_the_path() {
  set_up; put $A/other.txt "x"; back_up
  local out; out=$($BB history $A/never.txt 2>&1) || true
  [[ $out == *never.txt* ]] || fail "it does not name the file: $out"
  shows_only "$out"
}

test_history_asks_for_root_by_itself_and_lets_nobody_else_in() {
  set_up; put $A/letter.txt "dear bank"; back_up
  # alice may use sudo, and bob may not
  shows_only "$(as alice $BB history /home/alice/letter.txt)" "$ID"
  local out
  if out=$(as bob $BB history /home/alice/letter.txt 2>&1); then fail "bob got in: $out"; fi
  shows_only "$out"
}
