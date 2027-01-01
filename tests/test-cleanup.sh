# shellcheck shell=bash disable=SC2086,SC2154
# The cleanup after a good backup: what stays, how often, and what happens when it fails or is cut off

of_host() { $BB restic snapshots --host "$1" --json | jq -r 'sort_by(.time)[] | "\(.short_id) \(.time)"'; }
room() { store size --json ":s3:laptop/laptop" | jq .bytes; }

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

none_gone() { # backups from before, and why
  local gone; gone=$(comm -23 <(sort <<<"$1") <($BB restic snapshots --json | jq -r '.[] | "\(.short_id) \(.time)"' | sort))
  [[ -z $gone ]] || fail "$2, and $(wc -l <<<"$gone") backups are gone"
}

# The line of status about a cleanup that failed
says_failed() { local out; out=$($BB status 2>&1 </dev/null) || fail "status: $out"; grep -iE 'clean-?up.*fail|fail.*clean-?up' <<<"$out"; }

# Three more backups on one day long ago. Of these the rules keep none
more_old_ones() {
  local hour; OLD=""
  for hour in 08 12 20; do quiet $BB restic backup --tag bazzite-backup --time "$(date +%F -d '-500 days') $hour:00:00" /etc/hostname; done
  OLD=$(of_host laptop | grep "$(date +%F -d '-500 days')")
  (( $(wc -l <<<"$OLD") == 3 )) || fail "the made-up backups are not there: $OLD"
}

# Starts a run, and kills all of it as soon as something is so. Says no when it was over before
cut_off_when() {
  setsid $BB run </dev/null >/tmp/cut.out 2>&1 & local run=$!
  until "$@"; do kill -0 $run 2>/dev/null || { tail -n 3 /tmp/cut.out; return 1; }; done
  kill -9 -- -$run || return 1
  wait $run 2>/dev/null || true
}
locks() { store lsf ":s3:laptop/laptop/locks" 2>/dev/null || true; }

test_cleanup_keeps_14_days_8_weeks_and_12_months_when_nothing_else_is_set() {
  set_up; two_years; put $A/letter.txt "dear bank"
  local before; before=$(of_host laptop)
  (( $(room) > 8000000 )) || fail "the film is not in the bucket, so no room can be won"
  quiet $BB run
  left_as "$before" 14 8 12
  (( $(room) < 8000000 )) || fail "the old backups are gone from the list, and still take their room"
  all_come_back
}

test_cleanup_goes_by_the_numbers_of_the_settings_file() {
  set_up; two_years
  printf 'KEEP_DAILY=3\nKEEP_WEEKLY=0\nKEEP_MONTHLY=5\n' >> /etc/bazzite-backup/config
  local before; before=$(of_host laptop)
  quiet $BB run
  left_as "$before" 3 0 5
}

test_cleanup_leaves_the_backups_of_another_computer_alone() {
  set_up; two_years
  local before other; before=$(of_host laptop); other=$(of_host desktop)
  quiet $BB run
  (( $(of_host laptop | wc -l) < $(wc -l <<<"$before") )) || fail "nothing was cleaned up"
  none_gone "$other" "the cleanup of laptop ran"
}

test_cleanup_deletes_nothing_when_the_numbers_are_wrong() {
  set_up; two_years
  local before numbers out; before=$(of_host laptop)
  cp /etc/bazzite-backup/config /tmp/config
  for numbers in "0 0 0" "many 8 12"; do
    read -r d w m <<<"$numbers"
    { cat /tmp/config; printf 'KEEP_DAILY=%s\nKEEP_WEEKLY=%s\nKEEP_MONTHLY=%s\n' "$d" "$w" "$m"; } > /etc/bazzite-backup/config
    out=$(timeout 180 $BB run 2>&1 </dev/null) || true
    none_gone "$before" "the numbers are $numbers"
    (( $(of_host laptop | wc -l) > $(wc -l <<<"$before") )) || fail "the numbers are $numbers, and no backup was made: $out"
    [[ $out == *KEEP_* ]] || fail "it does not say that the numbers $numbers are wrong: $(tail -n 3 <<<"$out")"
    before=$(of_host laptop); days_pass 8
  done
}

test_cleanup_comes_at_most_once_a_week() {
  set_up; two_years
  quiet $BB run
  (( $(of_host laptop | wc -l) < 100 )) || fail "the first run cleaned nothing up"
  more_old_ones
  quiet $BB run;              none_gone "$OLD" "the last cleanup was a moment ago"
  days_pass 5; quiet $BB run; none_gone "$OLD" "the last cleanup was 5 days ago"
  days_pass 3; quiet $BB run
  ! of_host laptop | grep -qF "$OLD" || fail "the last cleanup was 8 days ago, and the old backups are still there"
}

test_cleanup_does_not_come_after_a_backup_that_failed() {
  set_up; two_years
  echo 'EXTRA_PATHS="/etc /not-there"' >> /etc/bazzite-backup/config
  local before; before=$(of_host laptop)
  if timeout 180 $BB run </dev/null; then fail "run says that all is well, and a path is missing"; fi
  none_gone "$before" "the backup failed"
}

test_a_failed_cleanup_is_told_and_the_backup_still_counts() {
  set_up; two_years; at_the_desktop
  store purge :s3:laptop/laptop/data   # a new backup can be made, and the old ones cannot be read
  put $A/letter.txt "dear bank"
  timeout 180 $BB run </dev/null || fail "the backup counts as failed: run ended with $?"
  [[ -s /var/lib/bazzite-backup/last-success ]] || fail "the time of the success was not kept"
  [[ $($BB restic dump latest /run/bazzite-backup/home/alice/letter.txt) == "dear bank" ]] || fail "the file is not in the backup"
  says_failed || fail "status does not say that the cleanup failed: $($BB status 2>&1)"
  ! $BB status | grep -i 'last failure' || fail "status says that the backup failed"
  grep -iE '^alice: .*clean-?up' /tmp/notices || fail "alice got no notice about the cleanup: '$(</tmp/notices)'"
  ! grep -i 'backup failed' /tmp/notices || fail "the notice says that the backup failed"
}

test_a_good_cleanup_is_silent_and_ends_what_was_said_about_a_failed_one() {
  set_up; two_years; at_the_desktop
  rm -rf /tmp/data; store copy :s3:laptop/laptop/data /tmp/data; store purge :s3:laptop/laptop/data
  quiet $BB run
  says_failed || fail "status does not say that the cleanup failed"
  store copy /tmp/data :s3:laptop/laptop/data; : > /tmp/notices; days_pass 8
  quiet $BB run
  ! says_failed || fail "the cleanup went well, and status still says that it failed"
  [[ ! -s /tmp/notices ]] || fail "a notice came although all went well: $(</tmp/notices)"
}

# The list of the store looks right, and only reading the data shows the damage
test_cleanup_reads_a_part_of_the_data_and_tells_what_is_damaged() {
  set_up; echo RESTIC_PACK_SIZE=4 >> /etc/bazzite-backup/config   # many small files in the bucket
  head -c 100M /dev/urandom > $A/film
  quiet $BB run
  ! says_failed || fail "the cleanup failed before anything was damaged"
  # every file in the bucket but those with the names of the backup, which the laptop has too and would miss at once
  local f size; rm -rf /tmp/data
  while IFS=';' read -r f size; do
    [[ -z $(find /var/cache/bazzite-backup -name "${f##*/}") ]] || continue
    mkdir -p "/tmp/data/${f%/*}"; head -c "$size" /dev/zero > "/tmp/data/$f"
  done < <(store lsf -R --files-only --format ps ":s3:laptop/laptop/data")
  (( $(find /tmp/data -type f | wc -l) > 10 )) || fail "too few files to damage"
  store copy --ignore-times /tmp/data :s3:laptop/laptop/data
  # 2 % of them is one file, drawn by lot. Now and then that is one of the few that are whole
  for _ in 1 2 3 4 5; do
    days_pass 8; timeout 180 $BB run </dev/null || fail "the backup counts as failed: run ended with $?"
    if says_failed; then
      # a week later another small part could be good by chance. So all is read, and the message stays
      days_pass 8; timeout 180 $BB run </dev/null || fail "the backup counts as failed: run ended with $?"
      says_failed || fail "the damage is still there, and is not told any more"
      return 0
    fi
  done
  fail "nearly all data in the bucket is damaged, and nothing tells it"
}

some_data() { [[ -n $(store lsf -R --files-only ":s3:laptop/laptop/data" 2>/dev/null) ]]; }
test_a_run_cut_off_while_it_sends_does_not_stop_the_next_one() {
  set_up; put $A/letter.txt "dear bank"; head -c 400M /dev/urandom > $A/film
  cut_off_when some_data || fail "the run was over before it could be cut off"
  [[ -z $(ids) ]] || fail "the run was over before it could be cut off"
  [[ -n $(locks) ]] || fail "nothing was left behind, so this test shows nothing"
  rm $A/film; echo "dear aunt" > $A/letter.txt
  old_ones_that_must_go
  local before; before=$(of_host laptop)
  quiet $BB run
  [[ $($BB restic dump latest /run/bazzite-backup/home/alice/letter.txt) == "dear aunt" ]] || fail "the next backup does not hold the letter as it is now"
  left_as "$before" 1 0 0
  ! says_failed || fail "the cleanup of the next run failed"
  [[ -z $(locks) ]] || fail "the lock of the run that was cut off is still there"
  ! mountpoint -q /run/bazzite-backup/home || fail "the homes are still mounted from the run that was cut off"
  all_come_back
}
# Old backups in the repository that is there, and a rule that keeps none of them
old_ones_that_must_go() { more_old_ones; printf 'KEEP_DAILY=1\nKEEP_WEEKLY=0\nKEEP_MONTHLY=0\n' >> /etc/bazzite-backup/config; }

fewer_than() { (( $(store lsf ":s3:laptop/laptop/snapshots" | wc -l) < $1 )); }
test_a_run_cut_off_while_it_cleans_up_does_not_stop_the_next_one() {
  set_up; two_years; put $A/letter.txt "dear bank"
  cut_off_when fewer_than "$($BB restic snapshots --json | jq length)" || fail "no cleanup was seen that could be cut off"
  [[ -n $(locks) ]] || fail "nothing was left behind, so this test shows nothing"
  echo "dear aunt" > $A/letter.txt; days_pass 8
  quiet $BB run
  [[ $($BB restic dump latest /run/bazzite-backup/home/alice/letter.txt) == "dear aunt" ]] || fail "the next backup does not hold the letter as it is now"
  ! says_failed || fail "the cleanup of the next run failed"
  all_come_back
}

test_a_run_leaves_the_lock_of_a_backup_that_is_going_on() {
  set_up; two_years
  rm -f /tmp/slow; mkfifo /tmp/slow
  $BB restic backup --stdin --host desktop < /tmp/slow >/tmp/slow.out 2>&1 & local other=$!
  exec 9>/tmp/slow; echo "the first half" >&9
  for _ in $(seq 100); do [[ -z $(locks) ]] || break; sleep 0.1; done
  local lock; lock=$(locks); [[ -n $lock ]] || fail "the other backup did not begin"
  quiet $BB run 9>&-
  [[ $(locks) == *"$lock"* ]] || fail "the lock of the other backup was taken away"
  echo "the second half" >&9; exec 9>&-
  wait $other || fail "the other backup failed: $(tail -n 3 /tmp/slow.out)"
}
