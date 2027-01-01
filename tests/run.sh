#!/usr/bin/bash
# Runs the tests: tests/run.sh [part of a test's name]...    Several at the same time do not disturb each other
# All of it happens in containers that are thrown away: a RustFS, and a made-up laptop. Their network has no way out, and nothing
# of this computer is changed. It needs podman, because the made-up laptop has a systemd of its own.
set -euo pipefail
ENGINE=podman
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
N=bazzite-backup-test-$$
IMAGE=localhost/bazzite-backup-test
STORE_IMAGE=docker.io/rustfs/rustfs:1.1.0

down() {
  "$ENGINE" rm -f -v "$N-laptop" "$N-store" >/dev/null 2>&1 || true
  "$ENGINE" network rm "$N" >/dev/null 2>&1 || true
}
trap down EXIT

"$ENGINE" build -q -t "$IMAGE" -f "$HERE/Containerfile" "$HERE" >/dev/null
"$ENGINE" network create --internal "$N" >/dev/null
"$ENGINE" run -d --name "$N-store" --network "$N" --network-alias store \
  -e RUSTFS_ACCESS_KEY=admin -e RUSTFS_SECRET_KEY=throwaway-admin -e RUSTFS_CHECK_UPDATE=false "$STORE_IMAGE" >/dev/null

# Two buckets, each with a key of its own that opens no other. The key has the name of the bucket. They get what every bucket on a well
# kept store gets: versions, a rule that clears old ones after 30 days, and a policy that lets the key delete files but no old version.
"$ENGINE" exec -i "$N-store" sh -s >/dev/null <<'X'
set -e
export RC_CONFIG_DIR=/tmp/rc
i=0; until curl -s -o /dev/null http://127.0.0.1:9000/; do i=$((i+1)); [ $i -lt 60 ] || exit 1; sleep 1; done; sleep 2
rc alias set store http://127.0.0.1:9000 admin throwaway-admin
cat > /tmp/rule.json <<'P'
{"rules":[{"id":"old-versions","status":"Enabled","prefix":"","noncurrentVersionExpiration":{"noncurrentDays":30},"expiredObjectDeleteMarker":true}]}
P
for b in laptop second; do
cat > /tmp/$b.json <<P
{"Version":"2012-10-17","Statement":[
 {"Effect":"Allow","Resource":["arn:aws:s3:::$b"],"Action":["s3:ListBucket","s3:GetBucketLocation","s3:ListBucketMultipartUploads"]},
 {"Effect":"Allow","Resource":["arn:aws:s3:::$b/*"],"Action":["s3:GetObject","s3:PutObject","s3:DeleteObject","s3:AbortMultipartUpload","s3:ListMultipartUploadParts"]}]}
P
rc bucket create store/$b --with-versioning
rc bucket lifecycle rule import store/$b /tmp/rule.json
rc admin policy create store $b /tmp/$b.json
rc admin user add store $b throwaway-key-of-$b
rc admin policy attach store $b --user $b
done
X

# SYS_ADMIN: the script mounts the homes read-only before it reads them. /dev/fuse: open shows the backups as folders
"$ENGINE" run -d --name "$N-laptop" --hostname laptop --network "$N" --cap-add SYS_ADMIN --device /dev/fuse --security-opt label=disable \
  --systemd=always -v "$HERE/..:/src:ro" "$IMAGE" >/dev/null
"$ENGINE" exec "$N-laptop" /src/tests/inside.sh "$@"
