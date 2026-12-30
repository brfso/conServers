#!/usr/bin/env bats
#
# Unit tests for lib/sync.sh. curl and the token command are replaced by
# stubs, so no network access happens. Fixtures contain fictitious data only.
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
  # shellcheck source=../lib/sync.sh
  source "$BATS_TEST_DIRNAME/../lib/sync.sh"
  FIXTURES="$BATS_TEST_DIRNAME/fixtures"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUBS"
  PATH="$STUBS:$PATH"
  export STUB_LOG="$BATS_TEST_TMPDIR/curl.log"
  export STUB_BODY="$FIXTURES/valid.csv"
  export STUB_CODE=200
  CONSERVERS_CONFIG="$BATS_TEST_TMPDIR/config"
  CONSERVERS_INVENTORY="$BATS_TEST_TMPDIR/conf/servers.csv"
  CONSERVERS_SHEET_ID="sheet-ID_123"
  CONSERVERS_SHEET_GID=42
  CONSERVERS_TOKEN_COMMAND="fake-token-command --flag"

  cat > "$STUBS/fake-token-command" <<'STUB'
#!/usr/bin/env bash
[ "$1" = "--flag" ] || exit 9
printf 'ya29.secret-token\n'
STUB
  # Records its arguments and stdin, writes STUB_BODY to --output and
  # prints STUB_CODE like --write-out '%{http_code}' would.
  cat > "$STUBS/curl" <<'STUB'
#!/usr/bin/env bash
out=""
printf 'ARGS %s\n' "$*" >> "$STUB_LOG"
while [ $# -gt 0 ]; do
  [ "$1" = "--output" ] && out=$2
  shift
done
printf 'STDIN %s\n' "$(cat)" >> "$STUB_LOG"
[ -n "${STUB_FAIL:-}" ] && { echo "curl: (6) Could not resolve host" >&2; exit 6; }
cp "$STUB_BODY" "$out"
printf '%s' "$STUB_CODE"
STUB
  chmod +x "$STUBS/fake-token-command" "$STUBS/curl"
}

# stat flags differ between BSD and GNU; the ls mode string does not.
# shellcheck disable=SC2012
mode_of() {
  ls -ld "$1" | cut -c1-10
}

@test "sync_export_url builds the CSV export URL" {
  [ "$(sync_export_url)" = "https://docs.google.com/spreadsheets/d/sheet-ID_123/export?format=csv&gid=42" ]
}

@test "sync_main downloads, validates and installs the inventory" {
  run --separate-stderr sync_main
  [ "$status" -eq 0 ]
  [ "$output" = "Inventory updated: 4 servers, 2 clients, 0 rows skipped." ]
  cmp -s "$FIXTURES/valid.csv" "$CONSERVERS_INVENTORY"
  [ "$(mode_of "$CONSERVERS_INVENTORY")" = "-rw-------" ]
}

@test "the token goes to curl through stdin, never as an argument" {
  run --separate-stderr sync_main
  [ "$status" -eq 0 ]
  grep -q '^STDIN header = "Authorization: Bearer ya29.secret-token"$' "$STUB_LOG"
  if grep '^ARGS' "$STUB_LOG" | grep -q secret-token; then false; fi
  grep '^ARGS' "$STUB_LOG" | grep -q -- "--proto =https"
}

@test "the token never reaches the output" {
  STUB_CODE=403
  run --separate-stderr sync_main
  [[ $output != *secret-token* && $stderr != *secret-token* ]]
}

@test "a missing sheet id is reported" {
  CONSERVERS_SHEET_ID=""
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  [[ $stderr == *"CONSERVERS_SHEET_ID is not set"* ]]
}

@test "a malformed sheet id or gid is rejected" {
  CONSERVERS_SHEET_ID="abc/../x"
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  [[ $stderr == *"malformed"* ]]
  CONSERVERS_SHEET_ID="abc"
  CONSERVERS_SHEET_GID="0&x=1"
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  [[ $stderr == *"malformed"* ]]
}

@test "a failing token command suggests how to authenticate" {
  CONSERVERS_TOKEN_COMMAND=false
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  [[ $stderr == *"gcloud auth login --enable-gdrive-access"* ]]
  [ ! -e "$STUB_LOG" ]
}

@test "HTTP 401 and 403 suggest how to authenticate" {
  for STUB_CODE in 401 403; do
    run --separate-stderr sync_main
    [ "$status" -eq 1 ]
    [[ $stderr == *"access denied (HTTP $STUB_CODE)"* ]]
  done
}

@test "HTTP 404 points to the sheet settings" {
  STUB_CODE=404
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  [[ $stderr == *"check CONSERVERS_SHEET_ID"* ]]
}

@test "a sign-in page served with status 200 is rejected" {
  printf '<!DOCTYPE html><html><body>Sign in</body></html>\n' > "$BATS_TEST_TMPDIR/login.html"
  STUB_BODY="$BATS_TEST_TMPDIR/login.html"
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  [[ $stderr == *"web page instead of CSV"* ]]
}

@test "a network error is reported" {
  export STUB_FAIL=1
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  [[ $stderr == *"download failed"* ]]
}

@test "a failed sync keeps the current inventory" {
  mkdir -p "$(dirname "$CONSERVERS_INVENTORY")"
  cp "$FIXTURES/with_port.csv" "$CONSERVERS_INVENTORY"
  for body in missing_column.csv header_only.csv; do
    STUB_BODY="$FIXTURES/$body"
    run --separate-stderr sync_main
    [ "$status" -eq 1 ]
    cmp -s "$FIXTURES/with_port.csv" "$CONSERVERS_INVENTORY"
  done
  STUB_CODE=500
  run --separate-stderr sync_main
  [ "$status" -eq 1 ]
  cmp -s "$FIXTURES/with_port.csv" "$CONSERVERS_INVENTORY"
}

@test "skipped rows are counted and reported by line only" {
  STUB_BODY="$FIXTURES/invalid_rows.csv"
  run --separate-stderr sync_main
  [ "$status" -eq 0 ]
  [ "$output" = "Inventory updated: 1 servers, 1 clients, 6 rows skipped." ]
  [[ $stderr == *"line 3 skipped"* ]]
  [[ $stderr != *"ProxyCommand"* ]]
}

@test "no temporary files are left behind" {
  export TMPDIR="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$TMPDIR"
  run --separate-stderr sync_main
  [ "$status" -eq 0 ]
  STUB_CODE=403
  run --separate-stderr sync_main
  [ -z "$(ls -A "$TMPDIR")" ]
  local leftovers=("$(dirname "$CONSERVERS_INVENTORY")"/.servers.*)
  [ ! -e "${leftovers[0]}" ]
}

@test "--from-file imports a local CSV without network access" {
  run --separate-stderr sync_main --from-file "$FIXTURES/reordered.csv"
  [ "$status" -eq 0 ]
  [ "$output" = "Inventory updated: 1 servers, 1 clients, 0 rows skipped." ]
  [ ! -e "$STUB_LOG" ]
  cmp -s "$FIXTURES/reordered.csv" "$CONSERVERS_INVENTORY"
}

@test "--from-file reports unreadable files and missing arguments" {
  run --separate-stderr sync_main --from-file "$BATS_TEST_TMPDIR/nope.csv"
  [ "$status" -eq 1 ]
  [[ $stderr == *"cannot read"* ]]
  run --separate-stderr sync_main --from-file
  [ "$status" -eq 1 ]
  [[ $stderr == *"needs a file"* ]]
}

@test "sync rejects unknown options and prints help" {
  run --separate-stderr sync_main --bogus
  [ "$status" -eq 1 ]
  run sync_main --help
  [ "$status" -eq 0 ]
  [[ $output == *"--from-file FILE"* ]]
}
