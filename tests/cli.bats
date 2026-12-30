#!/usr/bin/env bats
#
# Tests for the conservers command in dry run mode, with menu choices fed
# through stdin. Every test runs with a temporary HOME and fictitious data.
#
# shellcheck source-path=SCRIPTDIR

bats_require_minimum_version 1.5.0

setup() {
  CLI="$BATS_TEST_DIRNAME/../conservers.sh"
  FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  export HOME="$BATS_TEST_TMPDIR/home"
  export CONSERVERS_DRY_RUN=1
  export CONSERVERS_SYSTEM_CONFIG="$BATS_TEST_TMPDIR/no-system-config"
  unset XDG_CONFIG_HOME SSH_KEY CONSERVERS_CONFIG CONSERVERS_INVENTORY \
    CONSERVERS_KEYS_FILE CONSERVERS_SSH_KEY
  CONF_DIR="$HOME/.config/conservers"
  mkdir -p "$CONF_DIR"
  use_inventory valid.csv
}

use_inventory() {
  cp "$FIXTURES/$1" "$CONF_DIR/servers.csv"
  chmod 600 "$CONF_DIR/servers.csv"
}

# stat flags differ between BSD and GNU; the ls mode string does not.
# shellcheck disable=SC2012
mode_of() {
  ls -ld "$1" | cut -c1-10
}

ssh_line() {
  printf 'ssh -i %s -p 22 -- %s \n' "$HOME/.ssh/id_rsa" "$1"
}

@test "--help prints usage" {
  run "$CLI" --help
  [ "$status" -eq 0 ]
  [[ $output == *"Usage: conservers.sh [OPTIONS] [FILTER]"* ]]
  [[ $output == *"$CONF_DIR/servers.csv"* ]]
}

@test "an unknown option fails" {
  run --separate-stderr "$CLI" --bogus
  [ "$status" -eq 1 ]
  [[ $stderr == *"unknown option: --bogus"* ]]
}

@test "--update points to the sync command" {
  run --separate-stderr "$CLI" --update
  [ "$status" -eq 1 ]
  [[ $stderr == *"--update was replaced by: conservers.sh sync"* ]]
}

@test "a missing inventory tells where to put it" {
  rm "$CONF_DIR/servers.csv"
  run --separate-stderr "$CLI"
  [ "$status" -eq 1 ]
  [[ $stderr == *"no inventory at $CONF_DIR/servers.csv"* ]]
  [[ $stderr == *"conservers.sh sync"* ]]
}

@test "an inventory without valid rows fails" {
  use_inventory header_only.csv
  run --separate-stderr "$CLI"
  [ "$status" -eq 1 ]
  [[ $stderr == *"no valid servers"* ]]
}

@test "an inventory readable by others triggers a warning" {
  chmod 644 "$CONF_DIR/servers.csv"
  run --separate-stderr "$CLI" front
  [ "$status" -eq 0 ]
  [[ $stderr == *"chmod 600"* ]]
}

@test "a filter with one match connects right away" {
  run --separate-stderr "$CLI" FRONT
  [ "$status" -eq 0 ]
  [ "$output" = "$(ssh_line ec2-user@203.0.113.10)" ]
}

@test "a filter without matches fails" {
  run --separate-stderr "$CLI" nothing-like-this
  [ "$status" -eq 1 ]
  [[ $stderr == *'no server matches "nothing-like-this"'* ]]
}

@test "a filter with several matches offers a menu" {
  run --separate-stderr "$CLI" globex <<< "2"
  [ "$status" -eq 0 ]
  [[ $stderr == *"1) globex-db-qas (QAS)"* ]]
  [[ $stderr == *"2) globex-api-dev (DEV)"* ]]
  [ "$output" = "$(ssh_line vapp@api.dev.globex.example)" ]
}

@test "an exact name is not shadowed by longer names" {
  use_inventory prefix.csv
  run --separate-stderr "$CLI" web1
  [ "$status" -eq 0 ]
  [ "$output" = "$(ssh_line ec2-user@203.0.113.101)" ]
}

@test "the menu picks the right server when names share a prefix" {
  use_inventory prefix.csv
  run --separate-stderr "$CLI" <<< $'1\n1'
  [ "$status" -eq 0 ]
  [[ $stderr == *"1) web1 (PRD)"* ]]
  [[ $stderr == *"2) web10 (PRD)"* ]]
  [[ $stderr == *"3) web1-dev (DEV)"* ]]
  [ "$output" = "$(ssh_line ec2-user@203.0.113.101)" ]
}

@test "rows that fail validation are never offered" {
  use_inventory prefix.csv
  run --separate-stderr "$CLI" <<< "1"
  [[ $stderr != *"web-bad"* ]]
  [[ $stderr == *"line 5 skipped, invalid user"* ]]
}

@test "the menu goes client, then server, and keeps the server menu open" {
  run --separate-stderr "$CLI" <<< $'2\n1\n2'
  [ "$status" -eq 0 ]
  [[ $stderr == *"1) ACME"* ]]
  [[ $stderr == *"2) Globex"* ]]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "$(ssh_line ubuntu@198.51.100.20)" ]
  [ "${lines[1]}" = "$(ssh_line vapp@api.dev.globex.example)" ]
}

@test "Back returns to the client menu and Quit exits" {
  run --separate-stderr "$CLI" <<< $'1\n3\n3'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(grep -c 'Select the client:' <<< "$stderr")" -eq 2 ]
}

@test "Quit in the server menu exits" {
  run --separate-stderr "$CLI" <<< $'1\n4\n1'
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "an invalid choice is reported and asked again" {
  run --separate-stderr "$CLI" <<< $'9\nx\n1\n2'
  [ "$status" -eq 0 ]
  [ "$(grep -c 'Invalid option' <<< "$stderr")" -eq 2 ]
  [ "$output" = "$(ssh_line ec2-user@203.0.113.10)" ]
}

@test "the key mapped to the cloud account is used" {
  echo "ops@acme-cloud.example ~/.ssh/acme.pem" > "$CONF_DIR/keys"
  run --separate-stderr "$CLI" front
  [ "$output" = "ssh -i $HOME/.ssh/acme.pem -p 22 -- ec2-user@203.0.113.10 " ]
}

@test "the command works through a symlink" {
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  ln -s "$CLI" "$BATS_TEST_TMPDIR/bin/conservers"
  run --separate-stderr "$BATS_TEST_TMPDIR/bin/conservers" front
  [ "$status" -eq 0 ]
  [ "$output" = "$(ssh_line ec2-user@203.0.113.10)" ]
}

@test "sync --from-file installs the inventory with mode 600" {
  rm "$CONF_DIR/servers.csv"
  run --separate-stderr "$CLI" sync --from-file "$FIXTURES/valid.csv"
  [ "$status" -eq 0 ]
  [ "$output" = "Inventory updated: 4 servers, 2 clients, 0 rows skipped." ]
  [ "$(mode_of "$CONF_DIR/servers.csv")" = "-rw-------" ]
  run --separate-stderr "$CLI" front
  [ "$output" = "$(ssh_line ec2-user@203.0.113.10)" ]
}

@test "-- lets sync be used as a filter" {
  run --separate-stderr "$CLI" -- sync
  [ "$status" -eq 1 ]
  [[ $stderr == *'no server matches "sync"'* ]]
}
