#!/usr/bin/env bash
#
# Inventory parsing and validation for conServers.
#
# The inventory is a CSV file (RFC 4180) with a header row. Columns are
# matched by header name, so their order does not matter. Each valid row
# is printed as one record, with fields separated by the ASCII unit
# separator (0x1F, available as $INVENTORY_FS) so that empty fields
# survive "IFS=$INVENTORY_FS read":
#
#   client  env  name  user  address  port  cloud_account  ssh_key
#
# Read records with:
#
#   while IFS=$INVENTORY_FS read -r client env name user address port cloud key; do
#
# Invalid rows are skipped with a warning on stderr that names the line
# number and the failing field, never the row contents.
#
# Must stay compatible with bash 3.2 (macOS default) and BSD awk.

# This file is meant to be sourced by bash; other shells parse it differently.
if [ -z "${BASH_VERSION:-}" ]; then
  echo "conservers: lib/inventory.sh requires bash" >&2
  return 1
fi

# Header names, matched case-insensitively. Override them in the config.
: "${CONSERVERS_COL_CLOUD_ACCOUNT:=Conta nuvem}"
: "${CONSERVERS_COL_NAME:=Nome do servidor}"
: "${CONSERVERS_COL_CLIENT:=cliente}"
: "${CONSERVERS_COL_ENV:=env}"
: "${CONSERVERS_COL_USER:=user}"
: "${CONSERVERS_COL_ADDRESS:=Endereço}"
: "${CONSERVERS_COL_PORT:=port}"
: "${CONSERVERS_COL_SSH_KEY:=ssh_key}"

: "${CONSERVERS_ALLOWED_ENVS:=PRD QAS DEV}"
: "${CONSERVERS_DEFAULT_PORT:=22}"

INVENTORY_FS=$'\037'

is_valid_user() {
  local re='^[a-z_][a-z0-9_.-]{0,31}$'
  [[ $1 =~ $re ]]
}

is_valid_port() {
  local re='^[0-9]{1,5}$'
  [[ $1 =~ $re ]] || return 1
  (( 10#$1 >= 1 && 10#$1 <= 65535 ))
}

is_valid_ipv4() {
  local re='^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$'
  local i
  [[ $1 =~ $re ]] || return 1
  for i in 1 2 3 4; do
    (( 10#${BASH_REMATCH[$i]} <= 255 )) || return 1
  done
}

is_valid_ipv6() {
  local re='^[0-9A-Fa-f:]+$'
  [[ $1 == *:*:* && $1 =~ $re ]]
}

is_valid_hostname() {
  local label='[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?'
  local re="^${label}(\\.${label})*\$" numeric='^[0-9.]+$'
  # Dotted digits are an address, not a name: leave them to is_valid_ipv4.
  [[ $1 =~ $numeric ]] && return 1
  (( ${#1} <= 253 )) && [[ $1 =~ $re ]]
}

is_valid_address() {
  is_valid_ipv4 "$1" || is_valid_ipv6 "$1" || is_valid_hostname "$1"
}

is_valid_env() {
  local env
  for env in $CONSERVERS_ALLOWED_ENVS; do
    [[ $1 == "$env" ]] && return 0
  done
  return 1
}

is_valid_label() {
  local re='^[^-[:cntrl:]][^[:cntrl:]]*$'
  [[ $1 =~ $re ]]
}

# An empty key is valid: it means "resolve the key from the config".
is_valid_key_path() {
  [[ -z $1 ]] || is_valid_label "$1"
}

# Print "line client env name user address port cloud_account ssh_key"
# for every data row of the CSV file, without validation. Fields are separated by
# the ASCII unit separator (0x1F) so that empty fields survive "read".
# Missing optional columns are printed as empty fields. Exits 2 when a
# required column is missing from the header.
inventory_extract() {
  # Byte semantics keep the BOM check and header matching locale independent.
  LC_ALL=C awk \
    -v c_cloud="$CONSERVERS_COL_CLOUD_ACCOUNT" \
    -v c_name="$CONSERVERS_COL_NAME" \
    -v c_client="$CONSERVERS_COL_CLIENT" \
    -v c_env="$CONSERVERS_COL_ENV" \
    -v c_user="$CONSERVERS_COL_USER" \
    -v c_address="$CONSERVERS_COL_ADDRESS" \
    -v c_port="$CONSERVERS_COL_PORT" \
    -v c_key="$CONSERVERS_COL_SSH_KEY" '
    function norm(s) {
      gsub(/^[ \t]+|[ \t]+$/, "", s)
      return tolower(s)
    }
    function clean(s) {
      gsub(/[\t\r\n\037]+/, " ", s)
      gsub(/^ +| +$/, "", s)
      return s
    }
    # Split one CSV record into f[1..n]; returns n.
    function parse(rec, f,    n, i, c, q, cur) {
      n = 0; q = 0; cur = ""
      for (i = 1; i <= length(rec); i++) {
        c = substr(rec, i, 1)
        if (q) {
          if (c == "\"") {
            if (substr(rec, i + 1, 1) == "\"") { cur = cur "\""; i++ }
            else q = 0
          } else cur = cur c
        } else if (c == "\"") q = 1
        else if (c == ",") { f[++n] = cur; cur = "" }
        else cur = cur c
      }
      f[++n] = cur
      return n
    }
    function col(name, required,    k) {
      k = norm(name)
      if (k in idx) return idx[k]
      if (required) {
        printf "inventory: missing column \"%s\"\n", name > "/dev/stderr"
        failed = 1
      }
      return 0
    }
    function get(i) { return i ? clean(f[i]) : "" }
    {
      sub(/\r$/, "")
      if (pending) rec = rec "\n" $0
      else { rec = $0; start = NR }
      # A record continues while it has an odd number of quotes.
      tmp = rec
      if (gsub(/"/, "", tmp) % 2) { pending = 1; next }
      pending = 0
    }
    !header_done {
      if (start == 1 && substr(rec, 1, 3) == "\357\273\277") rec = substr(rec, 4)
      n = parse(rec, f)
      for (i = 1; i <= n; i++) idx[norm(f[i])] = i
      i_cloud = col(c_cloud, 1); i_name = col(c_name, 1)
      i_client = col(c_client, 1); i_env = col(c_env, 1)
      i_user = col(c_user, 1); i_address = col(c_address, 1)
      i_port = col(c_port, 0); i_key = col(c_key, 0)
      if (failed) exit 2
      header_done = 1
      next
    }
    {
      if (rec ~ /^[ \t,]*$/) next
      delete f
      parse(rec, f)
      printf "%d\037%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n", start,
        get(i_client), get(i_env), get(i_name), get(i_user), get(i_address),
        get(i_port), get(i_cloud), get(i_key)
    }
    END {
      if (failed) exit 2
      if (!header_done) { print "inventory: empty file" > "/dev/stderr"; exit 2 }
    }
  ' "$1"
}

# Print the valid records of the inventory file, sorted by client and
# then by name. Returns 2 when the file cannot be parsed.
inventory_load() {
  local file=$1 extracted line client env name user address port cloud key bad
  if [[ ! -r $file ]]; then
    echo "inventory: cannot read $file" >&2
    return 2
  fi
  extracted=$(inventory_extract "$file") || return 2
  [[ -z $extracted ]] && return 0
  while IFS=$INVENTORY_FS read -r line client env name user address port cloud key; do
    [[ -z $port ]] && port=$CONSERVERS_DEFAULT_PORT
    bad=""
    is_valid_label "$client" || bad="client"
    is_valid_label "$name" || bad="${bad:+$bad, }name"
    is_valid_env "$env" || bad="${bad:+$bad, }env"
    is_valid_user "$user" || bad="${bad:+$bad, }user"
    is_valid_address "$address" || bad="${bad:+$bad, }address"
    is_valid_port "$port" || bad="${bad:+$bad, }port"
    is_valid_key_path "$key" || bad="${bad:+$bad, }ssh_key"
    if [[ -n $bad ]]; then
      echo "inventory: line $line skipped, invalid $bad" >&2
      continue
    fi
    printf '%s\037%s\037%s\037%s\037%s\037%s\037%s\037%s\n' \
      "$client" "$env" "$name" "$user" "$address" "$port" "$cloud" "$key"
  done <<< "$extracted" | LC_ALL=C sort -t "$INVENTORY_FS" -k1,1 -k3,3
}
