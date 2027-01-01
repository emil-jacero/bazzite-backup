# shellcheck shell=bash disable=SC2086,SC2154
# init against S3

in_bucket() { store lsf -R --files-only ":s3:$1" | wc -l; }

test_init_sets_up_a_backup_from_nothing() {
  put $A/letter.txt "dear bank"
  init_s3 laptop || fail "init ended with $?"
  quiet $BB run
  [[ $($BB restic dump latest /run/bazzite-backup/home/alice/letter.txt) == "dear bank" ]] || fail "the file is not in the backup"
  (( $(in_bucket laptop) > 0 )) || fail "nothing is in the bucket"
}

test_init_keeps_the_key_and_the_password_from_other_people() {
  local out f
  out=$(init_s3 laptop 2>&1) || fail "init: $out"
  while read -r f; do
    grep -qF -e throwaway-key-of-laptop -e "$REPO_PASSWORD" "$f" || continue
    [[ $(stat -c '%a %U' "$f") == "600 root" ]] || fail "$f has the key or the password in it, and is $(stat -c '%a %U' "$f")"
  done < <(find /etc/bazzite-backup -type f)
  [[ $out != *throwaway-key-of-laptop* && $out != *"$REPO_PASSWORD"* ]] || fail "init shows the key or the password: $out"
}

test_init_takes_the_secret_from_a_file() {
  (umask 077; echo throwaway-key-of-laptop > /root/made-up-secret)
  BB_REPO_PASSWORD=$REPO_PASSWORD timeout 120 $BB init --yes --s3-endpoint "$STORE" --s3-bucket laptop --s3-key laptop \
    --s3-secret-file /root/made-up-secret </dev/null || fail "init ended with $?"
  quiet $BB run
}

test_init_asks_for_the_secret_and_does_not_show_it() {
  local out
  out=$( (sleep 3; echo throwaway-key-of-laptop; sleep 20) | BB_REPO_PASSWORD=$REPO_PASSWORD timeout 120 script -qec \
    "$BB init --s3-endpoint $STORE --s3-bucket laptop --s3-key laptop --repo-name laptop" /dev/null) || fail "init: $out"
  [[ $out != *throwaway-key-of-laptop* ]] || fail "the secret stands on the screen: $out"
  quiet $BB run
}

test_init_takes_new_values_over_those_of_the_old_settings() {
  init_s3 laptop || fail "the first init ended with $?"
  quiet $BB run
  local before; before=$(in_bucket laptop)
  init_s3 second || fail "the second init ended with $?"
  quiet $BB run
  (( $(in_bucket second) > 0 )) || fail "nothing is in the new bucket"
  (( $(in_bucket laptop) == before )) || fail "the backup still went to the old bucket"
}

test_init_goes_to_s3_when_the_old_settings_are_for_the_restic_server() {
  printf 'BACKEND=rest\nRESTIC_REPOSITORY=rest:http://192.0.2.1:30248/alice/laptop\nBACKUP_USERS="auto"\nEXTRA_PATHS="/etc"\n' > /etc/bazzite-backup/config
  (umask 077; printf 'RESTIC_REST_USERNAME=alice\nRESTIC_REST_PASSWORD=old\n' > /etc/bazzite-backup/secrets)
  init_s3 laptop || fail "init ended with $?"
  quiet $BB run
  (( $(in_bucket laptop) > 0 )) || fail "nothing is in the bucket"
}

test_init_a_second_time_keeps_the_settings_and_the_backups() {
  init_s3 laptop || fail "the first init ended with $?"
  back_up; local first=$ID
  echo KEEP_MONTHLY=24 >> /etc/bazzite-backup/config   # set by hand
  timeout 120 $BB init --yes </dev/null || fail "the second init ended with $?"
  back_up
  grep -qx KEEP_MONTHLY=24 /etc/bazzite-backup/config || fail "the number that was set by hand is gone"
  [[ $(ids | head -n 1) == "$first" ]] || fail "the backup from before is gone"
  (( $(ids | wc -l) == 2 )) || fail "there are $(ids | wc -l) backups, and not 2"
}

# restic by itself tries a refused key again for many minutes, and says nothing meanwhile
test_init_says_no_to_a_wrong_secret_soon_and_can_be_done_again() {
  local code=0
  BB_S3_SECRET=wrong BB_REPO_PASSWORD=$REPO_PASSWORD timeout 60 $BB init --yes --s3-endpoint "$STORE" --s3-bucket laptop --s3-key laptop </dev/null || code=$?
  (( code != 0 )) || fail "init is content with a wrong secret"
  (( code != 124 )) || fail "init said nothing for a minute"
  init_s3 laptop || fail "init with the right secret ended with $?"
}
