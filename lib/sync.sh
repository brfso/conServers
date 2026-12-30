#!/usr/bin/env bash
#
# Inventory sync for conServers: download the private Google Sheet as CSV,
# or import a CSV saved from the browser, validate it and replace the local
# inventory atomically.
#
# Requires lib/config.sh and lib/inventory.sh. Must stay compatible with
# bash 3.2 (macOS default) and BSD tools.

# This file is meant to be sourced by bash; other shells parse it differently.
if [ -z "${BASH_VERSION:-}" ]; then
  echo "conservers: lib/sync.sh requires bash" >&2
  return 1
fi

: "${CONSERVERS_SHEET_ID:=}"
: "${CONSERVERS_SHEET_GID:=0}"
# Prints an OAuth access token with Google Drive read access.
: "${CONSERVERS_TOKEN_COMMAND:=gcloud auth print-access-token}"

SYNC_AUTH_HINT="authenticate with: gcloud auth login --enable-gdrive-access"

sync_export_url() {
  printf 'https://docs.google.com/spreadsheets/d/%s/export?format=csv&gid=%s\n' \
    "$CONSERVERS_SHEET_ID" "$CONSERVERS_SHEET_GID"
}

# Download the sheet into the given file. The token is passed to curl
# through stdin, so it never shows up in the process list.
sync_download() {
  local out=$1 token code
  local id_re='^[A-Za-z0-9_-]+$' gid_re='^[0-9]+$'
  if [[ -z $CONSERVERS_SHEET_ID ]]; then
    echo "sync: CONSERVERS_SHEET_ID is not set in $CONSERVERS_CONFIG" >&2
    return 1
  fi
  if [[ ! $CONSERVERS_SHEET_ID =~ $id_re || ! $CONSERVERS_SHEET_GID =~ $gid_re ]]; then
    echo "sync: CONSERVERS_SHEET_ID or CONSERVERS_SHEET_GID is malformed" >&2
    return 1
  fi
  # Word splitting is intended: the setting holds a command and its arguments.
  # shellcheck disable=SC2086
  if ! token=$($CONSERVERS_TOKEN_COMMAND 2>/dev/null) || [[ -z $token ]]; then
    echo "sync: could not get an access token; $SYNC_AUTH_HINT" >&2
    return 1
  fi
  if [[ $token == *[[:space:]\"\\]* ]]; then
    echo "sync: the access token command printed an unexpected value" >&2
    return 1
  fi
  code=$(printf 'header = "Authorization: Bearer %s"\n' "$token" |
    curl --silent --show-error --location --proto '=https' --max-time 60 \
      --config - --output "$out" --write-out '%{http_code}' "$(sync_export_url)") || {
    echo "sync: download failed" >&2
    return 1
  }
  case $code in
    200) ;;
    401|403) echo "sync: access denied (HTTP $code); $SYNC_AUTH_HINT" >&2; return 1 ;;
    404) echo "sync: spreadsheet not found (HTTP 404); check CONSERVERS_SHEET_ID and CONSERVERS_SHEET_GID" >&2; return 1 ;;
    *) echo "sync: unexpected HTTP status $code" >&2; return 1 ;;
  esac
  # Google answers some auth failures with a sign-in page and status 200.
  if head -c 512 "$out" | LC_ALL=C grep -qi '<html\|<!doctype'; then
    echo "sync: received a web page instead of CSV; $SYNC_AUTH_HINT" >&2
    return 1
  fi
}

# Validate a CSV file and print "<valid rows> <clients> <skipped rows>".
# Fails when the header is wrong or no row is valid.
sync_validate() {
  local file=$1 records warnings valid clients skipped
  warnings=$(mktemp "${TMPDIR:-/tmp}/conservers.XXXXXX")
  if ! records=$(inventory_load "$file" 2>"$warnings"); then
    cat "$warnings" >&2
    rm -f "$warnings"
    return 1
  fi
  skipped=$(grep -c 'skipped' "$warnings" || true)
  cat "$warnings" >&2
  rm -f "$warnings"
  valid=$(printf '%s' "$records" | grep -c . || true)
  if (( valid == 0 )); then
    echo "sync: no valid rows, keeping the current inventory" >&2
    return 1
  fi
  clients=$(printf '%s\n' "$records" | cut -d "$INVENTORY_FS" -f1 | sort -u | grep -c .)
  printf '%s %s %s\n' "$valid" "$clients" "$skipped"
}

# Validate the new CSV and move it over the inventory, mode 600.
sync_install() {
  local src=$1 dest=$2 summary dir tmp valid clients skipped
  summary=$(sync_validate "$src") || return 1
  dir=$(dirname "$dest")
  mkdir -p "$dir"
  tmp=$(mktemp "$dir/.servers.XXXXXX")
  chmod 600 "$tmp"
  if ! cat "$src" > "$tmp" || ! mv -f "$tmp" "$dest"; then
    rm -f "$tmp"
    echo "sync: could not write $dest" >&2
    return 1
  fi
  read -r valid clients skipped <<< "$summary"
  echo "Inventory updated: $valid servers, $clients clients, $skipped rows skipped."
}

# Entry point for "conservers sync [--from-file FILE]".
sync_main() {
  local from="" download rc
  while [[ $# -gt 0 ]]; do
    case $1 in
      --from-file)
        [[ $# -ge 2 ]] || { echo "sync: --from-file needs a file" >&2; return 1; }
        from=$2
        shift
        ;;
      -h|--help)
        cat <<END
Usage: conservers sync [--from-file FILE]

Download the inventory spreadsheet as CSV, validate it and replace
$CONSERVERS_INVENTORY.

Without options, the sheet set by CONSERVERS_SHEET_ID and CONSERVERS_SHEET_GID
is downloaded with a Google access token from: $CONSERVERS_TOKEN_COMMAND

  --from-file FILE   Import a CSV saved from the browser instead
END
        return 0
        ;;
      *) echo "sync: unknown option: $1" >&2; return 1 ;;
    esac
    shift
  done

  if [[ -n $from ]]; then
    [[ -r $from ]] || { echo "sync: cannot read $from" >&2; return 1; }
    sync_install "$from" "$CONSERVERS_INVENTORY"
    return
  fi

  download=$(mktemp "${TMPDIR:-/tmp}/conservers.XXXXXX")
  chmod 600 "$download"
  rc=0
  sync_download "$download" && sync_install "$download" "$CONSERVERS_INVENTORY" || rc=$?
  rm -f "$download"
  return "$rc"
}
