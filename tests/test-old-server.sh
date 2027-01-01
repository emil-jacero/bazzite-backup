# shellcheck shell=bash disable=SC2086,SC2154
# init on a laptop that backed up to the restic server until now

# init for the bucket, with no word about the password
init_again() { BB_S3_SECRET=throwaway-key-of-laptop timeout 120 $BB init --yes --s3-endpoint "$STORE" --s3-bucket laptop --s3-key laptop </dev/null; }

kept_as_it_was() {
  local f
  for f in config secrets repo-password; do
    [[ -f $OLD/$f ]] || fail "$OLD/$f is not there"
    cmp -s "$OLD/$f" "/tmp/old/$f" || fail "$OLD/$f is not as the old one was"
  done
}

test_init_keeps_the_settings_and_the_login_of_the_old_server_in_a_folder_of_their_own() {
  set_up_old
  init_again || fail "init ended with $?"
  kept_as_it_was
  ! grep -rqE 'rest:|BACKEND|RESTIC_REST|login-of-the-old-server' /etc/bazzite-backup/{config,secrets} || fail "something of the old server is still in the new settings"
  # what has nothing to do with the server goes on
  # shellcheck disable=SC1091  # made by init
  [[ $(source /etc/bazzite-backup/config; echo "$BACKUP_USERS|$EXTRA_PATHS|$NOTIFY_DESKTOP") == "alice|/etc /opt|false" ]] || fail "what was set before is gone: $(</etc/bazzite-backup/config)"
}

test_only_root_can_read_what_is_kept_of_the_old_server() {
  set_up_old
  init_again || fail "init ended with $?"
  [[ $(stat -c '%a %U' $OLD) == "700 root" ]] || fail "$OLD is not there for root alone: $(stat -c '%a %U' $OLD 2>&1)"
  local f
  for f in config secrets repo-password; do
    [[ -s $OLD/$f ]] || fail "$OLD/$f is not there"
    ! as bob cat $OLD/$f >/dev/null 2>&1 || fail "bob can read $OLD/$f"
  done
}

test_the_password_of_the_old_backups_opens_the_new_ones_too() {
  put $A/letter.txt "dear bank"; set_up_old
  init_again || fail "init ended with $?"
  back_up
  [[ $(</etc/bazzite-backup/repo-password) == "$OLD_PASSWORD" ]] || fail "the laptop has another password now"
  [[ $(AWS_ACCESS_KEY_ID=laptop AWS_SECRET_ACCESS_KEY=throwaway-key-of-laptop RESTIC_PASSWORD=$OLD_PASSWORD \
    restic --no-cache -r "s3:$STORE/laptop/laptop" dump latest /run/bazzite-backup/home/alice/letter.txt) == "dear bank" ]] || fail "the old password does not open the new backup"
  kept_as_it_was
}

test_the_old_password_is_kept_when_a_new_one_is_given() {
  set_up_old
  init_s3 laptop || fail "init ended with $?"   # this one gives a password
  [[ $(</etc/bazzite-backup/repo-password) == "$REPO_PASSWORD" ]] || fail "the password that was given is not the one of the laptop"
  kept_as_it_was
}

test_an_init_that_fails_leaves_the_old_settings_where_they_are() {
  set_up_old
  if BB_S3_SECRET=wrong timeout 60 $BB init --yes --s3-endpoint "$STORE" --s3-bucket laptop --s3-key laptop </dev/null; then fail "init is content with a wrong secret"; fi
  local f
  for f in config secrets repo-password; do cmp "/etc/bazzite-backup/$f" "/tmp/old/$f" || fail "$f is not as it was"; done
  init_again || fail "init with the right secret ended with $?"
  kept_as_it_was
}

test_a_later_init_leaves_what_is_kept_of_the_old_server_alone() {
  set_up_old
  init_again || fail "the first init ended with $?"
  timeout 120 $BB init --yes </dev/null || fail "the second init ended with $?"
  init_s3 second || fail "init for another bucket ended with $?"
  kept_as_it_was
}

# The way back was gone, and then init came again: the folder is there already
test_init_after_the_way_back_loses_neither_login() {
  set_up_old; init_again || fail "the first init ended with $?"
  set_up_old login-of-a-second-time; init_again || fail "the second init ended with $?"
  local login
  for login in login-of-the-old-server login-of-a-second-time; do
    grep -rqF $login /etc/bazzite-backup || fail "$login is lost"
    ! as bob grep -rqsF $login /etc/bazzite-backup || fail "bob can read $login"
  done
}

test_init_makes_no_folder_for_an_old_server_when_there_was_none() {
  init_s3 laptop || fail "the first init ended with $?"
  init_s3 second || fail "the second init ended with $?"
  [[ ! -e $OLD ]] || fail "$OLD is there, and this laptop never had such a server"
}

test_before_init_the_settings_of_the_old_server_are_refused_aloud() {
  set_up_old; timer_on
  local out; if out=$($BB run 2>&1 </dev/null); then fail "a backup went to the old server: $out"; fi
  [[ $out == *init* ]] || fail "it does not name init: $out"
  out=$(timeout 30 $BB status 2>&1) || fail "status ended with $?"
  [[ $out == *WRONG*init* ]] || fail "status does not say what to do: $out"
  systemctl start bazzite-backup.service || true
  for _ in $(seq 50); do [[ ! -s /var/lib/bazzite-backup/last-failure ]] || break; sleep 0.2; done   # systemd starts the notice after the run has ended
  [[ -s /var/lib/bazzite-backup/last-failure ]] || fail "the timed run was skipped in silence: $(systemctl show bazzite-backup.service -p Result)"
}

test_no_password_is_in_the_backup_itself() {
  set_up_old; init_again || fail "init ended with $?"
  back_up
  local held; held=$($BB restic ls latest)
  [[ $held == */etc/bazzite-backup/config* && $held == */old-restic-server/config* ]] || fail "the settings are not in the backup, so this proves nothing"
  ! grep repo-password <<<"$held" || fail "the password is in the backup"
}
