# shellcheck shell=bash disable=SC2086,SC2154
# The guides and the examples, as far as a program can read them. Whether somebody can follow them is tried by following them

guides() { (cd /src && find README.md docs server config -type f \( -name '*.md' -o -name '*.example' \) 2>/dev/null | sort); }

# What a guide gives to be typed: its blocks of code and what stands in `...`, as "line number: code". Lines that end in \ are joined
code() { # guide
  awk '/^ *```/ {inside = !inside; next}
    inside { if (from == "") from = NR; if (sub(/\\$/, "")) {text = text $0; next} print from ": " text $0; text = from = ""; next }
    { rest = $0; while (match(rest, /`[^`]+`/)) { print NR ": " substr(rest, RSTART + 1, RLENGTH - 2); rest = substr(rest, RSTART + RLENGTH) } }' "/src/$1"
}
first() { code "$1" | grep -E -- "$2" | sed -n '1s/:.*//p' || true; }   # guide, pattern

test_the_restic_server_is_out_of_guides_examples_and_help() {
  local g found=""   # a line that sends somebody to version 0.1.0 for it may name it
  for g in $(guides); do
    found+=$(grep -nE 'BACKEND|RESTIC_REST|BB_REST|--rest-|--backend|rest:http|[Rr]est-server|REST server|truenas-maintenance' "/src/$g" | grep -v '0\.1\.0' | sed "s#^# $g:#" | head -n 2 || true)
  done
  [[ -z $found ]] || fail "it is still in: $found"
  ! $BB --help | grep -iE -- '--rest-|--backend|REST server' || fail "it is still in the help"
  if $BB init --yes --repo rest:http://192.0.2.1:30248/alice/laptop --s3-key x </dev/null; then fail "init takes the address of a restic server"; fi
}

test_the_example_of_the_settings_is_for_s3_and_can_be_used() {
  # shellcheck disable=SC1091
  [[ $(unset RESTIC_REPOSITORY; source /src/config/config.example; echo "${RESTIC_REPOSITORY:-}") == s3:https://*/*/* ]] || fail "the address in config.example is none of a bucket"
  grep -qE '^#?AWS_ACCESS_KEY_ID=' /src/config/secrets.example || fail "secrets.example does not show the key"
  set_up; local example; example=$(grep -E '^[A-Z_]+=' /src/config/config.example)
  mapfile -t example <<<"$example"
  settings_to "${example[@]}" || fail "settings does not take the lines of config.example"
}

test_every_setting_is_explained() {
  local key missing=""
  for key in $( (grep -oE '^#?[A-Z_]+=' /src/config/config.example | tr -d '#='; printf '%s\n' SCHEDULE KEEP_{DAILY,WEEKLY,MONTHLY} WARN_AFTER_DAYS) | sort -u); do
    grep -qF "\`$key\`" /src/docs/configuration.md || missing+=" $key"
  done
  [[ -z $missing ]] || fail "docs/configuration.md does not explain:$missing"
}

test_the_guides_name_only_commands_and_options_that_exist() {
  local help g line word wrong=""; help=$($BB --help)
  for g in $(guides); do
    while read -r line; do
      word=$(sed -E 's/.*backup //' <<<"$line")
      grep -qE "^  $word( |\$)" <<<"$help" || wrong+="$g: backup $word"$'\n'
    done < <(code "$g" | grep -vE 'restic backup' | grep -oE '(^|[ ;|&])(bazzite-)?backup [a-z]+')
    while read -r word; do
      grep -qE -- "$word( |\$)" <<<"$help" || wrong+="$g: init $word"$'\n'
    done < <(code "$g" | grep -E '(^|[ ;|&])(bazzite-)?backup init' | grep -oE -- ' --[a-z0-9-]+' | tr -d ' ')
  done
  [[ -z $wrong ]] || fail "the program does not know: $wrong"
}

test_the_guides_link_only_to_what_is_there() {
  local g to wrong=""
  for g in $(guides); do
    while read -r to; do
      [[ -z $to || $to == *://* || $to == mailto:* || -e $(dirname "/src/$g")/$to ]] || wrong+="$g: $to"$'\n'
    done < <(grep -oE '\]\([^)#]+' "/src/$g" | cut -c3-)
  done
  [[ -z $wrong ]] || fail "these links lead nowhere: $wrong"
}

# Somebody who starts at the README finds one guide, and it goes the whole way
test_the_setup_guide_goes_from_the_bucket_to_a_restored_file() {
  local guide init run back
  guide=$(grep -oE 'docs/[a-z0-9-]*setup[a-z0-9-]*\.md' /src/README.md | sort -u) || true
  [[ -n $guide && $guide != *$'\n'* && -f /src/$guide ]] || fail "the README has to lead to one setup guide, and leads to: $guide"
  init=$(first $guide '\bbackup init'); run=$(first $guide '\bbackup run|--run-now'); back=$(first $guide '\bbackup restore ')
  [[ -n $init && -n $run && -n $back ]] || fail "$guide lacks a step: init in line '$init', a backup in line '$run', restore in line '$back'"
  (( init <= run && run < back )) || fail "$guide has the steps in the wrong order: init $init, a backup $run, restore $back"
  head -n "$init" "/src/$guide" | grep -qi bucket || fail "$guide does not speak of the bucket before init"
  head -n "$init" "/src/$guide" | grep -qE 'install\.sh' || fail "$guide does not install the program before init"
  tr '\n' ' ' < "/src/$guide" | grep -qiE 'password +manager' || fail "$guide does not say that the password belongs in a password manager"
}

# What a program can see of it. The sentences around have to be read by somebody
test_no_guide_puts_the_password_on_a_server_or_in_a_repo() {
  local g found=""
  for g in $(guides); do
    found+=$(code "$g" | grep -iE 'passw' | grep -iE ' >>? ?[/~$"]|\b(tee|scp|rsync|ssh|sops|git|kubectl|rclone)\b' | sed "s#^# $g:#" || true)
  done
  [[ -z $found ]] || fail "the password is written or sent somewhere: $found"
}

test_the_guides_hold_no_address_of_a_home() {
  local g found=""
  for g in $(guides); do
    found+=$(grep -nE '\b(10\.[0-9]+|192\.168|172\.(1[6-9]|2[0-9]|3[01])|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7]))\.[0-9]+\.[0-9]+\b' "/src/$g" | sed "s#^# $g:#" || true)
    found+=$(grep -oE -- '(--s3-endpoint|s3:) ?https?://[^ /`]+' "/src/$g" | grep -vE '://(<|[a-z0-9.-]*example\.(com|org|net)|s3\.<)' | sed "s#^# $g: #" || true)
  done
  [[ -z $found ]] || fail "examples take made-up names such as s3.example.com: $found"
}
