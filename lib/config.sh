#!/usr/bin/env bash
#
# Configuration loading and SSH key resolution for conServers.
#
# Must stay compatible with bash 3.2 (macOS default) and BSD tools.

# This file is meant to be sourced by bash; other shells parse it differently.
if [ -z "${BASH_VERSION:-}" ]; then
  echo "conservers: lib/config.sh requires bash" >&2
  return 1
fi

config_dir() {
  printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/conservers"
}

# Replace a leading "~/" with $HOME.
expand_home() {
  # The literal tilde is intended: values come from config and CSV files.
  # shellcheck disable=SC2088
  case $1 in
    "~") printf '%s\n' "$HOME" ;;
    "~/"*) printf '%s\n' "$HOME/${1#"~/"}" ;;
    *) printf '%s\n' "$1" ;;
  esac
}

# Source the user config, or the system-wide config when there is no user
# config, then set defaults for everything left unset.
config_load() {
  local dir
  dir=$(config_dir)
  : "${CONSERVERS_CONFIG:=$dir/config}"
  : "${CONSERVERS_SYSTEM_CONFIG:=/etc/conservers.config}"
  if [[ -r $CONSERVERS_CONFIG ]]; then
    # shellcheck source=/dev/null
    . "$CONSERVERS_CONFIG"
  elif [[ -r $CONSERVERS_SYSTEM_CONFIG ]]; then
    # shellcheck source=/dev/null
    . "$CONSERVERS_SYSTEM_CONFIG"
  fi
  : "${CONSERVERS_INVENTORY:=$dir/servers.csv}"
  : "${CONSERVERS_KEYS_FILE:=$dir/keys}"
  # SSH_KEY is the setting name used before 0.2.0.
  : "${CONSERVERS_SSH_KEY:=${SSH_KEY:-$HOME/.ssh/id_rsa}}"
  CONSERVERS_INVENTORY=$(expand_home "$CONSERVERS_INVENTORY")
  CONSERVERS_KEYS_FILE=$(expand_home "$CONSERVERS_KEYS_FILE")
  CONSERVERS_SSH_KEY=$(expand_home "$CONSERVERS_SSH_KEY")
}

# Print the SSH key to use for a server. Precedence: the ssh_key column of
# the inventory row, then the keys file entry for the cloud account, then
# CONSERVERS_SSH_KEY.
#
# The keys file has one "<cloud account> <key path>" pair per line; blank
# lines and lines starting with "#" are ignored.
config_key_for() {
  local account=$1 row_key=$2 key=""
  if [[ -n $row_key ]]; then
    key=$row_key
  elif [[ -n $account && -r ${CONSERVERS_KEYS_FILE:-} ]]; then
    key=$(awk -v a="$account" '
      /^[ \t]*(#|$)/ { next }
      $1 == a { sub(/^[ \t]*[^ \t]+[ \t]+/, ""); sub(/[ \t]+$/, ""); print; exit }
    ' "$CONSERVERS_KEYS_FILE")
  fi
  [[ -z $key ]] && key=$CONSERVERS_SSH_KEY
  expand_home "$key"
}

# Warn and return 1 when the file is readable or writable by group or
# others. The inventory and keys file hold data that should stay private.
config_check_private() {
  local perms
  [[ -e $1 ]] || return 0
  # stat flags differ between BSD and GNU; the ls mode string does not.
  # shellcheck disable=SC2012
  perms=$(ls -ld "$1" | cut -c5-10)
  if [[ $perms == *[rwx]* ]]; then
    echo "conservers: $1 is accessible by other users, run: chmod 600 $1" >&2
    return 1
  fi
}
