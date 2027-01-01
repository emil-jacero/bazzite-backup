# shellcheck shell=bash disable=SC2086,SC2154
# What somebody sees who can read the whole bucket

# Every name and every content in both buckets, as the admin of the store gets them
look() {
  rm -rf /tmp/bucket; for b in laptop second; do store copy ":s3:$b" "/tmp/bucket/$b"; done
  (cd /tmp/bucket && find . && find . -type f -exec cat {} +) > /tmp/seen
}
can_read() { grep -qaiF -- "$1" /tmp/seen; }

test_nothing_in_the_bucket_can_be_read_without_the_password() {
  put $A/Documents/zebracrossing-plans.txt "the pineapple is hidden below the stairs"
  init_s3 laptop || fail "init ended with $?"
  quiet $BB run
  [[ $($BB restic ls latest) == *zebracrossing-plans.txt* ]] || fail "the file is not in the backup, so there is nothing to look for"
  look; grep -q data/ /tmp/seen || fail "no backup was found in the bucket"
  local word
  for word in zebracrossing "pineapple is hidden" alice "$REPO_PASSWORD" throwaway-key-of-laptop; do
    ! can_read "$word" || fail "'$word' can be read in the bucket"
  done
  # the search itself: it finds both when they do lie there in clear
  store copy $A/Documents/zebracrossing-plans.txt :s3:laptop/clear; look
  for word in zebracrossing "pineapple is hidden"; do can_read "$word" || fail "the search does not even find '$word' in clear"; done
}
