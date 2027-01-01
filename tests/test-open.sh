# shellcheck shell=bash disable=SC2086,SC2154
# open: all backups as folders, until Ctrl-C

# Starts open at a terminal. SCREEN is what stands there, KEYS takes what is typed, and AT is the folder
open_up() { # who
  local before; before=$(opened)
  SCREEN=$(mktemp); rm -f /tmp/keys; mkfifo /tmp/keys
  # what bash starts with & is deaf to Ctrl-C, and a person's terminal is not
  env --default-signal=INT,QUIT script -qec "runuser -u $1 -- $BB open" /dev/null < /tmp/keys > "$SCREEN" 2>&1 & OPEN=$!
  exec {KEYS}> /tmp/keys
  for _ in $(seq 300); do
    AT=$(grep -vxF "$before" < <(opened) | head -n 1) || true
    [[ -z $AT ]] || return 0
    kill -0 $OPEN 2>/dev/null || return 1
    sleep 0.1
  done
  return 1
}
ctrl_c() { # the KEYS and the OPEN that are meant
  printf '\003' >&"$1" || true
  for _ in $(seq 150); do kill -0 "$2" 2>/dev/null || return 0; sleep 0.1; done
  fail "15 seconds after Ctrl-C it still runs: $(<"$SCREEN")"
}
letters() { as "$1" find "$AT" -name letter.txt -type f -exec cat {} + 2>/dev/null | sort -u | tr '\n' ' '; }

test_open_shows_all_backups_as_folders_until_ctrl_c() {
  set_up
  head -c 3M /dev/urandom > $A/film; chown alice:alice $A/film; local sum; sum=$(sha256sum < $A/film)
  put $A/letter.txt one alice:alice 0600; back_up; echo two > $A/letter.txt; back_up; rm $A/letter.txt $A/film
  open_up alice || fail "nothing was opened: $(<"$SCREEN")"
  grep -qF "$AT" "$SCREEN" || fail "it does not say that the folder is $AT: $(<"$SCREEN")"
  # alice looks with her own rights, as Dolphin does
  [[ $(letters alice) == "one two " ]] || fail "alice sees the letters '$(letters alice)', and not both"
  # shellcheck disable=SC2016  # expanded by the bash of alice
  as alice bash -c 'cp "$(find "$1" -name film -type f 2>/dev/null | head -n 1)" ~/copy' _ "$AT" || fail "alice cannot copy the film"
  [[ $(sha256sum < $A/copy) == "$sum" ]] || fail "the copy is not as the film was"
  [[ -z $(letters bob) ]] || fail "bob reads the letters of alice"
  ctrl_c "$KEYS" $OPEN
  [[ -z $(opened) ]] || fail "$AT is still there after Ctrl-C"
}

test_open_ends_with_ctrl_c_also_when_a_window_stands_in_the_folder() {
  set_up; back_up
  open_up alice || fail "nothing was opened: $(<"$SCREEN")"
  (cd "$AT" && exec runuser -u alice -- sleep 60) & local window=$!
  sleep 1; ctrl_c "$KEYS" $OPEN
  [[ -z $(opened) ]] || fail "$AT is still there after Ctrl-C"
  kill $window 2>/dev/null || true
}

test_open_does_not_stand_in_the_way_of_a_backup_and_its_cleanup() {
  set_up; two_years; at_the_desktop
  open_up alice || fail "nothing was opened: $(<"$SCREEN")"
  quiet $BB run
  [[ ! -s /tmp/notices ]] || fail "a notice came: $(</tmp/notices)"
  (( $($BB restic snapshots --host laptop --json | jq length) < 50 )) || fail "the old backups were not cleaned up"
  ctrl_c "$KEYS" $OPEN
}

test_open_a_second_time_leaves_the_first_as_it_is() {
  set_up; put $A/letter.txt one; back_up
  open_up alice || fail "nothing was opened: $(<"$SCREEN")"
  local keys=$KEYS first=$OPEN at=$AT
  if open_up alice; then ctrl_c "$KEYS" $OPEN; fi   # a folder of its own or a refusal, both are good
  AT=$at; [[ $(letters alice) == "one " ]] || fail "the first folder does not show the letter any more"
  ctrl_c "$keys" $first
  [[ -z $(opened) ]] || fail "something is still open: $(opened)"
}

test_open_lets_nobody_in_who_may_not_use_sudo() {
  set_up; back_up
  if as bob timeout 20 $BB open; then fail "bob got in"; fi
  [[ -z $(opened) ]] || fail "something is open: $(opened)"
  open_up alice || fail "alice did not get in: $(<"$SCREEN")"
  ctrl_c "$KEYS" $OPEN
}
