#!/usr/bin/bash
# Runs every test in the made-up laptop. Started by run.sh, never by hand: it empties homes and settings.
set -uo pipefail
[[ -e /made-up-laptop ]] || { echo "this is not the container of the tests: start tests/run.sh" >&2; exit 2; }
for _ in $(seq 100); do [[ ! $(systemctl is-system-running 2>/dev/null) =~ ^(running|degraded)$ ]] || break; sleep 0.1; done
# The real laptop may run on its battery, and the service would be skipped for that
mkdir -p /run/systemd/system/bazzite-backup.service.d
printf '[Unit]\nConditionACPower=\n' > /run/systemd/system/bazzite-backup.service.d/any-power.conf
/src/install.sh >/dev/null 2>&1 || { echo "install.sh failed" >&2; exit 2; }

good=0 bad=0
for file in /src/tests/test-*.sh; do
  while read -r name; do
    [[ $name == *"${1:-}"* ]] || continue
    if out=$(bash -euo pipefail -c 'source /src/tests/lib.sh; source "$1"; reset; "$2"' - "$file" "$name" 2>&1); then
      echo "ok    $name"; good=$((good+1))
    else
      echo "FAIL  $name"; { tail -n 12 <<<"$out" | grep '^why:' >/dev/null || grep '^why:' <<<"$out"; tail -n 12 <<<"$out"; } | sed 's/^/        /'; bad=$((bad+1))
    fi
  done < <(sed -n 's/^\(test_[a-z0-9_]*\)() {.*/\1/p' "$file")
done
echo; echo "$good ok, $bad failed"
(( good + bad > 0 && bad == 0 ))
