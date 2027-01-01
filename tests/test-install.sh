# shellcheck shell=bash disable=SC2086,SC2154
# The short name, in install.sh and uninstall.sh

SHORT=/usr/local/bin/backup

test_install_gives_the_command_its_short_name() {
  set_up; put $A/letter.txt "dear bank"; back_up
  [[ $(backup version) == "$($BB version)" ]] || fail "backup is not there, or is another program"
  shows_only "$(as alice backup history /home/alice/letter.txt)" "$ID"
  quiet /src/install.sh   # again, over its own link
  [[ $(backup version) == "$($BB version)" ]] || fail "after a second install, backup does not work any more"
}

test_install_and_uninstall_leave_a_program_of_that_name_alone() {
  local kind before out
  for kind in file link dangling; do
    rm -f $SHORT /tmp/theirs
    case $kind in
      file)     printf '#!/bin/sh\necho theirs\n' > $SHORT; chmod 0755 $SHORT ;;
      link)     printf '#!/bin/sh\necho theirs\n' > /tmp/theirs; ln -s /tmp/theirs $SHORT ;;
      dangling) ln -s /tmp/theirs $SHORT ;;
    esac
    before=$(stat -c '%F %i %N %Y' $SHORT)
    out=$(/src/install.sh 2>&1) || true
    [[ $(stat -c '%F %i %N %Y' $SHORT) == "$before" ]] || fail "install.sh replaced the $kind of somebody else"
    [[ $out == *$SHORT* ]] || fail "install.sh does not say that $SHORT is taken: $out"
    /src/uninstall.sh >/dev/null 2>&1 || true
    [[ $(stat -c '%F %i %N %Y' $SHORT 2>&1) == "$before" ]] || fail "uninstall.sh took the $kind of somebody else away"
  done
}

test_uninstall_takes_the_short_name_the_schedule_and_the_daily_look_away() {
  init_s3 laptop || fail "init ended with $?"
  [[ -L $SHORT ]] || fail "$SHORT was never there"
  settings_to SCHEDULE=Sun || fail "settings ended with $?"
  quiet /src/uninstall.sh
  [[ ! -e $SHORT && ! -L $SHORT ]] || fail "$SHORT is still there"
  local left; left=$(find /etc/systemd/system -name 'bazzite-backup*'; systemctl list-units --all --no-legend 'bazzite-backup*.timer')
  [[ -z $left ]] || fail "this is left: $left"
  [[ -s /etc/bazzite-backup/config && -s /etc/bazzite-backup/repo-password ]] || fail "the settings and the password are gone, without --purge"
}
