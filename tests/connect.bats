#!/usr/bin/env bats
#
# Unit tests for lib/connect.sh. Fixtures contain fictitious data only.
#
# Tests assign CONSERVERS_* variables that are read by the sourced libraries.
# shellcheck disable=SC2034
# shellcheck source-path=SCRIPTDIR

bats_require_minimum_version 1.5.0

setup() {
  # shellcheck source=../lib/config.sh
  source "$BATS_TEST_DIRNAME/../lib/config.sh"
  # shellcheck source=../lib/inventory.sh
  source "$BATS_TEST_DIRNAME/../lib/inventory.sh"
  # shellcheck source=../lib/connect.sh
  source "$BATS_TEST_DIRNAME/../lib/connect.sh"
  FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  FS=$INVENTORY_FS
  CONSERVERS_KEYS_FILE="$BATS_TEST_TMPDIR/keys"
  CONSERVERS_SSH_KEY=/keys/default.pem
  REC="ACME${FS}PRD${FS}acme-app-front-prd${FS}ec2-user${FS}203.0.113.10${FS}2222${FS}ops@acme-cloud.example${FS}"
}

names() {
  awk -F "$INVENTORY_FS" '{ print $3 }'
}

@test "records_clients lists each client once, sorted" {
  result=$(inventory_load "$FIXTURES/valid.csv" | records_clients)
  [ "$result" = $'ACME\nGlobex' ]
}

@test "records_for_client matches the client column exactly" {
  result=$(inventory_load "$FIXTURES/valid.csv" | records_for_client Globex | names)
  [ "$result" = $'globex-api-dev\nglobex-db-qas' ]
  result=$(inventory_load "$FIXTURES/valid.csv" | records_for_client Glob)
  [ -z "$result" ]
}

@test "records_sort orders by environment list, then name" {
  result=$(inventory_load "$FIXTURES/valid.csv" | records_sort | names)
  [ "$result" = $'acme-app-back-prd, node 2\nacme-app-front-prd\nglobex-db-qas\nglobex-api-dev' ]
}

@test "records_sort honours CONSERVERS_ALLOWED_ENVS order" {
  CONSERVERS_ALLOWED_ENVS="DEV QAS PRD"
  result=$(inventory_load "$FIXTURES/valid.csv" | records_sort | names)
  [ "$result" = $'globex-api-dev\nglobex-db-qas\nacme-app-back-prd, node 2\nacme-app-front-prd' ]
}

@test "records_matching ignores case and matches substrings of the name" {
  result=$(inventory_load "$FIXTURES/valid.csv" | records_matching FRONT | names)
  [ "$result" = "acme-app-front-prd" ]
  result=$(inventory_load "$FIXTURES/valid.csv" | records_matching globex | names | sort)
  [ "$result" = $'globex-api-dev\nglobex-db-qas' ]
  result=$(inventory_load "$FIXTURES/valid.csv" | records_matching ACME-CLOUD)
  [ -z "$result" ]
}

@test "record_label shows name and environment" {
  [ "$(record_label "$REC")" = "acme-app-front-prd (PRD)" ]
}

@test "connect_ssh builds the command with key, port and option terminator" {
  connect_ssh "$REC"
  [ "${#CONNECT_CMD[@]}" -eq 7 ]
  [ "${CONNECT_CMD[*]}" = "ssh -i /keys/default.pem -p 2222 -- ec2-user@203.0.113.10" ]
}

@test "connect_ssh uses the key mapped to the cloud account" {
  echo "ops@acme-cloud.example /keys/acme.pem" > "$CONSERVERS_KEYS_FILE"
  connect_ssh "$REC"
  [ "${CONNECT_CMD[2]}" = "/keys/acme.pem" ]
}

@test "connect_upload passes port and key to scp" {
  connect_upload "$REC" "/tmp/local file.txt" "/home/ec2-user/in"
  [ "${CONNECT_CMD[0]}" = scp ]
  [ "${CONNECT_CMD[*]}" = "scp -i /keys/default.pem -P 2222 -- /tmp/local file.txt ec2-user@203.0.113.10:/home/ec2-user/in" ]
  [ "${CONNECT_CMD[6]}" = "/tmp/local file.txt" ]
}

@test "connect_download passes port and key to scp" {
  connect_download "$REC" "/var/log/app.log" "/tmp/out"
  [ "${CONNECT_CMD[*]}" = "scp -i /keys/default.pem -P 2222 -- ec2-user@203.0.113.10:/var/log/app.log /tmp/out" ]
}

@test "transfers reject empty or option-like remote paths" {
  CONNECT_CMD=()
  run --separate-stderr connect_upload "$REC" /tmp/file ""
  [ "$status" -eq 1 ]
  run --separate-stderr connect_download "$REC" "-oProxyCommand=id" /tmp
  [ "$status" -eq 1 ]
  [[ $stderr == *"invalid remote path"* ]]
}

@test "run_command prints a shell-quoted command in dry run mode" {
  CONSERVERS_DRY_RUN=1
  CONNECT_CMD=(scp -- "a b" "c'd")
  run run_command
  [ "$status" -eq 0 ]
  [ "$output" = "scp -- a\\ b c\\'d " ]
}

@test "run_command runs the command and returns its status" {
  CONNECT_CMD=(false)
  run run_command
  [ "$status" -eq 1 ]
  CONNECT_CMD=(echo hello)
  run run_command
  [ "$output" = hello ]
}
