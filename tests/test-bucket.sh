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

s3() { curl -s --aws-sigv4 aws:amz:us-east-1:s3 -u "$@"; }   # login, then what curl takes
test_the_key_of_the_laptop_cannot_delete_an_old_version_nor_the_rules() {
  put $A/letter.txt "dear bank"
  init_s3 laptop || fail "init ended with $?"
  back_up; local key=laptop:throwaway-key-of-laptop admin=admin:throwaway-admin object version code
  object=$(store lsf -R --files-only ":s3:laptop/laptop/snapshots"); object=laptop/snapshots/$object
  version=$(s3 $admin "$STORE/laptop?versions&prefix=$object" | sed -E 's/.*<VersionId>([^<]+)<.*/\1/' | tail -n 1)
  [[ $version =~ ^[0-9a-zA-Z-]+$ ]] || fail "no version of $object was found: $version"
  refused() { code=$(s3 $key -o /dev/null -w '%{http_code}' "$@"); [[ $code == 403 ]] || fail "the store answered $code to: $*"; }
  # the key may delete the file, and then the version is an old one
  code=$(s3 $key -o /dev/null -w '%{http_code}' -X DELETE "$STORE/laptop/$object"); [[ $code == 204 ]] || fail "the key cannot delete a file: $code"
  refused -X DELETE "$STORE/laptop/$object?versionId=$version"
  refused -X PUT -d '<VersioningConfiguration><Status>Suspended</Status></VersioningConfiguration>' "$STORE/laptop?versioning"
  refused -X DELETE "$STORE/laptop?lifecycle"
  [[ $(s3 $admin "$STORE/laptop?versions&prefix=$object") == *"$version"* ]] || fail "the old version is gone"
  [[ $(s3 $admin "$STORE/laptop?versioning") == *Enabled* ]] || fail "the versions are switched off"
  [[ $(s3 $admin "$STORE/laptop?lifecycle") == *'<NoncurrentDays>30<'* ]] || fail "the rule of 30 days is gone"
}

# All that leaves the laptop on its way to the store and to the monitoring goes through a relay that writes it down
test_the_password_is_never_sent() {
  put $A/letter.txt "dear bank"; rm -f /tmp/wire
  socat -r /tmp/wire TCP-LISTEN:9001,fork,reuseaddr TCP:store:9000 & local relay=$!
  # shellcheck disable=SC2064  # the number of now is meant
  trap "kill $relay 2>/dev/null || true" EXIT
  for _ in $(seq 50); do ! curl -s -o /dev/null http://localhost:9001/ || break; sleep 0.1; done
  STORE=http://localhost:9001 init_s3 laptop --ping-url http://localhost:9001/made-up-ping || fail "init ended with $?"
  back_up; quiet $BB history $A/letter.txt; quiet $BB restore $A/letter.txt; quiet $BB status
  local seen word
  for seen in "PUT /laptop/laptop/data/" "GET /made-up-ping"; do grep -qaF "$seen" /tmp/wire || fail "the relay did not see '$seen', so it proves nothing"; done
  for word in "$REPO_PASSWORD" "${REPO_PASSWORD// /%20}" "${REPO_PASSWORD// /+}" "$(printf %s "$REPO_PASSWORD" | base64)"; do
    ! grep -qaF -- "$word" /tmp/wire || fail "the password was sent, as '$word'"
  done
}
