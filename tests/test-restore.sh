# shellcheck shell=bash disable=SC2086,SC2154
# restore <path> [--from <backup>]

test_restore_brings_a_deleted_file_back_with_content_owner_and_rights() {
  set_up
  put $A/Documents/tax.ods "2025" alice:family 0640; back_up
  rm $A/Documents/tax.ods; back_up   # the newest backup does not hold it
  quiet $BB restore $A/Documents/tax.ods
  local f; f=$(restored $A/Documents tax .ods)
  holds "$f" 2025
  [[ $(stat -c '%U:%G %a' "$f") == "alice:family 640" ]] || fail "it is $(stat -c '%U:%G %a' "$f"), and was alice:family 640"
}

test_restore_leaves_an_existing_file_alone() {
  set_up
  put $A/tax.ods "from the backup"; back_up
  echo "worked on since" > $A/tax.ods
  quiet $BB restore $A/tax.ods
  holds $A/tax.ods "worked on since"
  holds "$(restored $A tax .ods)" "from the backup"
}

test_restore_twice_does_not_write_over_the_first() {
  set_up
  put $A/tax.ods "from the backup"; back_up
  quiet $BB restore $A/tax.ods
  local f; f=$(restored $A tax .ods)
  echo "worked on since" > "$f"
  timeout 180 $BB restore $A/tax.ods </dev/null || true   # another name or a refusal, both are good
  holds "$f" "worked on since"
}

test_restore_of_a_folder_twice_does_not_write_into_the_first() {
  set_up
  put $A/Documents/tax.ods "from the backup"; back_up
  quiet $BB restore $A/Documents
  local d; d=$(restored $A Documents "")
  echo "worked on since" > "$d/tax.ods"
  timeout 180 $BB restore $A/Documents </dev/null || true
  holds "$d/tax.ods" "worked on since"
}

test_restore_takes_the_newest_or_the_named_backup() {
  set_up
  put $A/tax.ods "2025"; back_up; local old=$ID
  echo 2026 > $A/tax.ods; back_up
  rm $A/tax.ods
  quiet $BB restore /home/alice/tax.ods
  local f; f=$(restored $A tax .ods); holds "$f" 2026; rm "$f"
  quiet $BB restore /home/alice/tax.ods --from "$old"
  holds "$(restored $A tax .ods)" 2025
}

test_restore_brings_a_folder_back_with_all_that_is_in_it() {
  set_up
  put $A/Documents/tax.ods "2025" alice:family 0640; put "$A/Documents/deep/er/a b.txt" "deep" bob:bob 0400; put $A/Documents/run.sh "#!/bin/sh" alice:alice 0755
  setfacl -m u:bob:r $A/Documents/run.sh
  mkdir $A/Documents/empty; ln -s ../nowhere $A/Documents/link; chmod 0700 $A/Documents/deep; chown bob:bob $A/Documents/empty
  local before; before=$(picture $A/Documents)
  back_up; rm -r $A/Documents
  quiet $BB restore $A/Documents
  diff <(echo "$before") <(picture "$(restored $A Documents "")") || fail "the folder is not as it was"
}

test_restore_brings_a_file_back_whose_folder_is_gone() {
  set_up
  put $A/Documents/old/tax.ods "2025"; back_up
  rm -r $A/Documents
  quiet $BB restore $A/Documents/old/tax.ods
  local f; f=$(restored $A/Documents/old tax .ods)
  [[ $(as alice cat "$f") == 2025 ]] || fail "alice cannot read it"
}

test_restore_reads_a_name_as_it_stands_and_not_as_a_pattern() {
  set_up
  put "$A/scan [1].pdf" "the one with brackets"; put "$A/scan 1.pdf" "the one that a pattern would find"; back_up
  rm "$A/scan [1].pdf"
  quiet $BB restore "$A/scan [1].pdf"
  holds "$(restored $A "scan [1]" .pdf)" "the one with brackets"
}

test_restore_takes_a_path_in_etc_as_it_is() {
  set_up
  put /etc/made-up.conf "x=1" root:root 0600; back_up
  rm /etc/made-up.conf
  quiet $BB restore /etc/made-up.conf
  local f; f=$(restored /etc made-up .conf); holds "$f" x=1
  [[ $(stat -c '%U:%G %a' "$f") == "root:root 600" ]] || fail "it is $(stat -c '%U:%G %a' "$f"), and was root:root 600"
}

test_restore_says_no_when_no_backup_holds_the_path() {
  set_up; put $A/other.txt "x"; back_up
  local out
  if out=$($BB restore $A/never.txt 2>&1 </dev/null); then fail "it says that all is well: $out"; fi
  [[ $out == *never.txt* ]] || fail "it does not name the file: $out"
  none_restored
}

test_restore_says_no_to_a_backup_that_is_not_there_or_does_not_hold_the_path() {
  set_up; back_up; local without=$ID
  put $A/tax.ods "2025"; back_up
  local from out
  for from in "$without" 00000000; do
    if out=$($BB restore $A/tax.ods --from "$from" 2>&1 </dev/null); then fail "--from $from went well: $out"; fi
    [[ $out == *"$from"* ]] || fail "it does not name the backup $from: $out"
  done
  none_restored
}

test_restore_asks_for_root_by_itself_and_lets_nobody_else_in() {
  set_up; put $A/letter.txt "dear bank" alice:alice 0600; back_up
  if as bob $BB restore /home/alice/letter.txt; then fail "bob got in"; fi
  none_restored
  as alice $BB restore /home/alice/letter.txt || fail "restore by alice ended with $?"
  local f; f=$(restored $A letter .txt); holds "$f" "dear bank"
  [[ $(stat -c '%U %a' "$f") == "alice 600" ]] || fail "it is $(stat -c '%U %a' "$f"), and was alice 600"
}

test_restore_keeps_the_ending_of_a_name_at_the_end() {
  set_up
  put $A/.bashrc "alias"; put $A/photos.tar.gz "packed"; put $A/README "read me"; back_up
  quiet $BB restore $A/.bashrc; quiet $BB restore $A/photos.tar.gz; quiet $BB restore $A/README
  local day; day=$($BB restic snapshots --json | jq -r '.[-1].time[0:10]')
  holds "$A/.bashrc.restored-$day" alias; holds "$A/photos.restored-$day.tar.gz" packed; holds "$A/README.restored-$day" "read me"
  # nothing of the work in between stays behind
  [[ -z $(find $A -name '.bazzite-backup-restore*') ]] || fail "a working folder was left behind"
}

test_a_whole_home_comes_back_on_a_new_computer() {
  put $A/Documents/letter.txt "dear bank" alice:alice 0600; put $A/.config/app.conf on alice:family 0640; ln -s Documents/letter.txt $A/link
  init_s3 laptop || fail "init ended with $?"
  back_up; local before; before=$(picture $A)
  rm -rf /etc/bazzite-backup/{config,secrets,repo-password} /var/lib/bazzite-backup /var/cache/bazzite-backup; find $A -mindepth 1 -delete; put $A/new.txt new
  init_s3 laptop || fail "init on the new computer ended with $?"
  quiet $BB restic restore latest:/run/bazzite-backup/home/alice --target $A   # as docs/restore.md says it
  rm $A/new.txt; [[ $(picture $A) == "$before" ]] || fail "the home is not as it was: $(diff <(echo "$before") <(picture $A))"
}
