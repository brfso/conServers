#!/usr/bin/env bats
#
# Unit tests for lib/inventory.sh. Fixtures contain fictitious data only.
#
# Tests assign CONSERVERS_* variables that are read by the sourced library.
# shellcheck disable=SC2034
# shellcheck source-path=SCRIPTDIR

bats_require_minimum_version 1.5.0

setup() {
  # shellcheck source=../lib/inventory.sh
  source "$BATS_TEST_DIRNAME/../lib/inventory.sh"
  FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  FS=$INVENTORY_FS
}

# "! cmd" does not fail a bats test under set -e, so assert failure explicitly.
refute() {
  if "$@"; then
    echo "expected failure: $*" >&2
    return 1
  fi
}

# --- is_valid_user ----------------------------------------------------------

@test "is_valid_user accepts common login names" {
  is_valid_user ec2-user
  is_valid_user ubuntu
  is_valid_user _svc
  is_valid_user deploy.bot
}

@test "is_valid_user rejects option-like, spaced and empty values" {
  refute is_valid_user "-oProxyCommand=id"
  refute is_valid_user "ec2 user"
  refute is_valid_user "Root"
  refute is_valid_user "1user"
  refute is_valid_user ""
  refute is_valid_user "user@host"
  refute is_valid_user "$(printf 'a%.0s' {1..33})"
}

# --- is_valid_port ----------------------------------------------------------

@test "is_valid_port accepts the 1-65535 range" {
  is_valid_port 1
  is_valid_port 22
  is_valid_port 2222
  is_valid_port 65535
  is_valid_port 022
}

@test "is_valid_port rejects out of range and non-numeric values" {
  refute is_valid_port 0
  refute is_valid_port 65536
  refute is_valid_port 99999
  refute is_valid_port -22
  refute is_valid_port 22a
  refute is_valid_port ""
}

# --- is_valid_address -------------------------------------------------------

@test "is_valid_address accepts IPv4, IPv6 and hostnames" {
  is_valid_address 203.0.113.10
  is_valid_address 0.0.0.0
  is_valid_address 255.255.255.255
  is_valid_address 2001:db8::1
  is_valid_address ::1
  is_valid_address host
  is_valid_address api.dev.globex.example
  is_valid_address a-b.example
}

@test "is_valid_address rejects options, bad octets and malformed names" {
  refute is_valid_address "-oProxyCommand=id"
  refute is_valid_address 203.0.113.300
  refute is_valid_address 203.0.113
  refute is_valid_address "-host.example"
  refute is_valid_address "host-.example"
  refute is_valid_address "host..example"
  refute is_valid_address "host example"
  refute is_valid_address "host;id"
  refute is_valid_address ""
}

# --- is_valid_env -----------------------------------------------------------

@test "is_valid_env uses the default allowed list" {
  is_valid_env PRD
  is_valid_env QAS
  is_valid_env DEV
  refute is_valid_env PROD
  refute is_valid_env prd
  refute is_valid_env ""
}

@test "is_valid_env honours CONSERVERS_ALLOWED_ENVS" {
  CONSERVERS_ALLOWED_ENVS="PROD STAGING"
  is_valid_env PROD
  is_valid_env STAGING
  refute is_valid_env PRD
}

# --- is_valid_label ---------------------------------------------------------

@test "is_valid_label accepts names with spaces and commas" {
  is_valid_label ACME
  is_valid_label "acme-app-back-prd, node 2"
}

@test "is_valid_label rejects empty, option-like and control characters" {
  refute is_valid_label ""
  refute is_valid_label "-x"
  refute is_valid_label "$(printf 'a\tb')"
}

# --- inventory_load ---------------------------------------------------------

@test "inventory_load parses the spreadsheet layout" {
  run inventory_load "$FIXTURES/valid.csv"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 4 ]
  [ "${lines[0]}" = "ACME${FS}PRD${FS}acme-app-back-prd, node 2${FS}ec2-user${FS}203.0.113.11${FS}22${FS}ops@acme-cloud.example${FS}" ]
  [ "${lines[1]}" = "ACME${FS}PRD${FS}acme-app-front-prd${FS}ec2-user${FS}203.0.113.10${FS}22${FS}ops@acme-cloud.example${FS}" ]
  [ "${lines[2]}" = "Globex${FS}DEV${FS}globex-api-dev${FS}vapp${FS}api.dev.globex.example${FS}22${FS}dev@globex.example${FS}" ]
  [ "${lines[3]}" = "Globex${FS}QAS${FS}globex-db-qas${FS}ubuntu${FS}198.51.100.20${FS}22${FS}dev@globex.example${FS}" ]
}

@test "inventory_load maps columns by header name, not position" {
  run inventory_load "$FIXTURES/reordered.csv"
  [ "$status" -eq 0 ]
  [ "$output" = "ACME${FS}PRD${FS}acme-app-front-prd${FS}ec2-user${FS}203.0.113.10${FS}22${FS}ops@acme-cloud.example${FS}" ]
}

@test "inventory_load handles a UTF-8 BOM and CRLF line endings" {
  run inventory_load "$FIXTURES/bom_crlf.csv"
  [ "$status" -eq 0 ]
  [ "$output" = "ACME${FS}PRD${FS}acme-app-front-prd${FS}ec2-user${FS}203.0.113.10${FS}22${FS}ops@acme-cloud.example${FS}" ]
}

@test "inventory_load uses the port column and falls back to the default" {
  run inventory_load "$FIXTURES/with_port.csv"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "ACME${FS}PRD${FS}acme-app-front-prd${FS}ec2-user${FS}203.0.113.10${FS}22${FS}ops@acme-cloud.example${FS}" ]
  [ "${lines[1]}" = "ACME${FS}PRD${FS}acme-bastion${FS}ec2-user${FS}203.0.113.30${FS}2222${FS}ops@acme-cloud.example${FS}" ]
}

@test "inventory_load honours CONSERVERS_DEFAULT_PORT" {
  CONSERVERS_DEFAULT_PORT=2200
  run inventory_load "$FIXTURES/valid.csv"
  [ "$status" -eq 0 ]
  [[ ${lines[0]} == *"${FS}2200${FS}"* ]]
}

@test "inventory_load reads the optional ssh_key column" {
  run --separate-stderr inventory_load "$FIXTURES/with_key.csv"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "ACME${FS}PRD${FS}acme-app-front-prd${FS}ec2-user${FS}203.0.113.10${FS}22${FS}ops@acme-cloud.example${FS}" ]
  [ "${lines[1]}" = "ACME${FS}PRD${FS}acme-bastion${FS}ec2-user${FS}203.0.113.30${FS}22${FS}ops@acme-cloud.example${FS}~/.ssh/acme-bastion.pem" ]
  [[ $stderr == *"line 4 skipped, invalid ssh_key"* ]]
}

@test "inventory records keep empty fields when read with INVENTORY_FS" {
  local client env name user address port cloud key
  IFS=$INVENTORY_FS read -r client env name user address port cloud key \
    < <(inventory_load "$FIXTURES/with_key.csv" 2>/dev/null)
  [ "$name" = "acme-app-front-prd" ]
  [ "$cloud" = "ops@acme-cloud.example" ]
  [ -z "$key" ]
}

@test "inventory_load handles quoted quotes, embedded newlines and blank rows" {
  run --separate-stderr inventory_load "$FIXTURES/quoting.csv"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  [ "${lines[0]}" = "ACME${FS}PRD${FS}acme \"quoted\"${FS}ec2-user${FS}203.0.113.11${FS}22${FS}ops@acme-cloud.example${FS}" ]
  [ "${lines[1]}" = "ACME${FS}PRD${FS}acme-multi line${FS}ec2-user${FS}203.0.113.10${FS}22${FS}ops@acme-cloud.example${FS}" ]
  [ -z "$stderr" ]
}

@test "inventory_load skips invalid rows and reports only line and field" {
  run --separate-stderr inventory_load "$FIXTURES/invalid_rows.csv"
  [ "$status" -eq 0 ]
  [ "$output" = "ACME${FS}PRD${FS}acme-ok${FS}ec2-user${FS}203.0.113.10${FS}22${FS}ops@acme-cloud.example${FS}" ]
  [[ $stderr == *"line 3 skipped, invalid user"* ]]
  [[ $stderr == *"line 4 skipped, invalid address"* ]]
  [[ $stderr == *"line 5 skipped, invalid address"* ]]
  [[ $stderr == *"line 6 skipped, invalid env"* ]]
  [[ $stderr == *"line 7 skipped, invalid user"* ]]
  [[ $stderr == *"line 8 skipped, invalid name"* ]]
  [[ $stderr != *"ProxyCommand"* ]]
  [[ $stderr != *"203.0.113"* ]]
}

@test "inventory_load fails when a required column is missing" {
  run --separate-stderr inventory_load "$FIXTURES/missing_column.csv"
  [ "$status" -eq 2 ]
  [ -z "$output" ]
  [[ $stderr == *'missing column "user"'* ]]
}

@test "inventory_load honours custom column names" {
  CONSERVERS_COL_USER="login"
  run --separate-stderr inventory_load "$FIXTURES/valid.csv"
  [ "$status" -eq 2 ]
  [[ $stderr == *'missing column "login"'* ]]
}

@test "inventory_load returns nothing for a header-only file" {
  run inventory_load "$FIXTURES/header_only.csv"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "inventory_load fails on an empty file" {
  run --separate-stderr inventory_load "$FIXTURES/empty.csv"
  [ "$status" -eq 2 ]
  [[ $stderr == *"empty file"* ]]
}

@test "inventory_load fails on a missing file" {
  run --separate-stderr inventory_load "$FIXTURES/does-not-exist.csv"
  [ "$status" -eq 2 ]
  [[ $stderr == *"cannot read"* ]]
}

@test "the library refuses to load outside bash" {
  command -v zsh >/dev/null || skip "zsh not installed"
  run zsh -c "source '$BATS_TEST_DIRNAME/../lib/inventory.sh'"
  [ "$status" -eq 1 ]
  [[ $output == *"requires bash"* ]]
}
