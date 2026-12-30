#!/usr/bin/env bash
#
# Server selection and ssh/scp command building for conServers.
#
# Works on inventory records as printed by inventory_load (lib/inventory.sh)
# and resolves keys through config_key_for (lib/config.sh).
#
# Must stay compatible with bash 3.2 (macOS default) and BSD awk.

# This file is meant to be sourced by bash; other shells parse it differently.
if [ -z "${BASH_VERSION:-}" ]; then
  echo "conservers: lib/connect.sh requires bash" >&2
  return 1
fi

# Command built by the connect_* functions, run by run_command.
CONNECT_CMD=()

# Print the distinct clients of the records read from stdin, sorted.
records_clients() {
  awk -F "$INVENTORY_FS" '!seen[$1]++ { print $1 }' | LC_ALL=C sort
}

# Print the records of one client, read from stdin.
records_for_client() {
  awk -F "$INVENTORY_FS" -v c="$1" '$1 == c'
}

# Print the records whose server name contains the text, ignoring case.
records_matching() {
  awk -F "$INVENTORY_FS" -v t="$1" 'index(tolower($3), tolower(t))'
}

# Sort records by environment, in the order of CONSERVERS_ALLOWED_ENVS,
# then by server name.
records_sort() {
  awk -F "$INVENTORY_FS" -v envs="$CONSERVERS_ALLOWED_ENVS" '
    BEGIN { n = split(envs, e, " "); for (i = 1; i <= n; i++) rank[e[i]] = i }
    { printf "%03d%s%s\n", ($2 in rank) ? rank[$2] : 999, FS, $0 }
  ' | LC_ALL=C sort -t "$INVENTORY_FS" -k1,1 -k4,4 | cut -d "$INVENTORY_FS" -f 2-
}

# Split a record into the R_* globals, which callers read.
# shellcheck disable=SC2034
record_parse() {
  IFS=$INVENTORY_FS read -r R_CLIENT R_ENV R_NAME R_USER R_ADDRESS R_PORT R_CLOUD R_KEY <<< "$1"
}

# Print the menu label of a record: "name (env)".
record_label() {
  record_parse "$1"
  printf '%s (%s)\n' "$R_NAME" "$R_ENV"
}

# Set R_TARGET ("user@address") and R_KEY_PATH for a record.
record_target() {
  record_parse "$1"
  R_TARGET="$R_USER@$R_ADDRESS"
  R_KEY_PATH=$(config_key_for "$R_CLOUD" "$R_KEY")
}

# Set CONNECT_CMD to an interactive ssh session for the record.
connect_ssh() {
  record_target "$1"
  CONNECT_CMD=(ssh -i "$R_KEY_PATH" -p "$R_PORT" -- "$R_TARGET")
}

# A remote path must be non-empty and must not look like an option.
is_valid_remote_path() {
  [[ -n $1 && $1 != -* ]] && is_valid_label "$1"
}

# Set CONNECT_CMD to copy a local file to a remote path.
connect_upload() {
  record_target "$1"
  is_valid_remote_path "$3" || { echo "conservers: invalid remote path" >&2; return 1; }
  CONNECT_CMD=(scp -i "$R_KEY_PATH" -P "$R_PORT" -- "$2" "$R_TARGET:$3")
}

# Set CONNECT_CMD to copy a remote path into a local directory.
connect_download() {
  record_target "$1"
  is_valid_remote_path "$2" || { echo "conservers: invalid remote path" >&2; return 1; }
  CONNECT_CMD=(scp -i "$R_KEY_PATH" -P "$R_PORT" -- "$R_TARGET:$2" "$3")
}

# Run CONNECT_CMD, or only print it when CONSERVERS_DRY_RUN is 1.
run_command() {
  if [[ ${CONSERVERS_DRY_RUN:-0} == 1 ]]; then
    printf '%q ' "${CONNECT_CMD[@]}"
    printf '\n'
    return 0
  fi
  "${CONNECT_CMD[@]}"
}
