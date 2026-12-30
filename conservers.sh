#!/usr/bin/env bash
#
# conServers: pick a server from the local inventory and connect to it.

set -o errexit
set -o pipefail
set -o nounset

# Resolve the library directory, following symlinks to this script.
script_dir() {
  local src=${BASH_SOURCE[0]} dir
  while [[ -L $src ]]; do
    dir=$(cd -P "$(dirname "$src")" && pwd)
    src=$(readlink "$src")
    [[ $src == /* ]] || src="$dir/$src"
  done
  cd -P "$(dirname "$src")" && pwd
}

find_lib_dir() {
  local base candidate
  base=$(script_dir)
  for candidate in "${CONSERVERS_LIB_DIR:-}" "$base/lib" "$base/../share/conservers/lib" \
    /usr/local/share/conservers/lib; do
    if [[ -n $candidate && -r $candidate/inventory.sh ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  echo "conservers: cannot find the conservers libraries" >&2
  return 1
}

LIB_DIR=$(find_lib_dir)
# shellcheck source=lib/config.sh
. "$LIB_DIR/config.sh"
config_load
# shellcheck source=lib/inventory.sh
. "$LIB_DIR/inventory.sh"
# shellcheck source=lib/connect.sh
. "$LIB_DIR/connect.sh"
# shellcheck source=lib/sync.sh
. "$LIB_DIR/sync.sh"

PROGRAM=$(basename "$0")

usage() {
  cat <<END
Usage: $PROGRAM [OPTIONS] [FILTER]
       $PROGRAM sync [--from-file FILE]

Pick a server from the inventory and connect to it with ssh.

With FILTER, only servers whose name contains FILTER (ignoring case) are
listed. A single match, or a server named exactly FILTER, connects right
away.

Commands:
  sync          Update the inventory from the spreadsheet (see: sync --help)

Options:
  -g, --gui     Use the graphical interface (requires zenity)
  -h, --help    Show this help

Use "$PROGRAM -- sync" to filter by the text "sync".

Inventory: $CONSERVERS_INVENTORY
END
}

die() {
  echo "$PROGRAM: $*" >&2
  exit 1
}

# Run an ssh session without leaving the menu when it fails.
connect() {
  connect_ssh "$1"
  run_command || echo "$PROGRAM: connection closed with status $?" >&2
}

# --- terminal interface -------------------------------------------------------

# Offer the records given as arguments until the user goes back or quits.
# Returns 1 when the user chooses Quit.
tui_servers() {
  local labels=() rec choice
  for rec in "$@"; do
    labels+=("$(record_label "$rec")")
  done
  while true; do
    echo "Select the server:" >&2
    PS3="Server: "
    choice=""
    select _ in "${labels[@]}" "Back" "Quit"; do
      if [[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY >= 1 && REPLY <= ${#labels[@]} + 2 )); then
        choice=$REPLY
        break
      fi
      echo "Invalid option, type a number from the list or Ctrl+C to exit." >&2
    done
    [[ -z $choice ]] && return 1
    (( choice == ${#labels[@]} + 1 )) && return 0
    (( choice == ${#labels[@]} + 2 )) && return 1
    connect "${@:choice:1}"
  done
}

tui_main() {
  local clients=() client choice rec selected
  while IFS= read -r client; do
    clients+=("$client")
  done < <(printf '%s\n' "${RECORDS[@]}" | records_clients)
  while true; do
    echo "Select the client:" >&2
    PS3="Client: "
    choice=""
    select _ in "${clients[@]}" "Quit"; do
      if [[ $REPLY =~ ^[0-9]+$ ]] && (( REPLY >= 1 && REPLY <= ${#clients[@]} + 1 )); then
        choice=$REPLY
        break
      fi
      echo "Invalid option, type a number from the list or Ctrl+C to exit." >&2
    done
    [[ -z $choice ]] && return 0
    (( choice == ${#clients[@]} + 1 )) && return 0
    selected=()
    while IFS= read -r rec; do
      selected+=("$rec")
    done < <(printf '%s\n' "${RECORDS[@]}" | records_for_client "${clients[choice - 1]}" | records_sort)
    tui_servers "${selected[@]}" || return 0
  done
}

# --- graphical interface ------------------------------------------------------

gui_info() {
  zenity --info --text="$1" 2>/dev/null || true
}

gui_main() {
  command -v zenity >/dev/null || die "GUI mode requires zenity"
  local client rec selected=() rows=() index action mode file dest
  client=$(printf '%s\n' "${RECORDS[@]}" | records_clients |
    zenity --list --title="conServers" --width=400 --height=600 --column="Client" 2>/dev/null) || return 0
  client=${client%%|*}
  [[ -z $client ]] && return 0

  while IFS= read -r rec; do
    selected+=("$rec")
  done < <(printf '%s\n' "${RECORDS[@]}" | records_for_client "$client" | records_sort)
  for index in "${!selected[@]}"; do
    rows+=("$((index + 1))" "$(record_label "${selected[index]}")")
  done
  index=$(zenity --list --title="Server" --width=500 --height=600 \
    --column="#" --column="Server" --hide-column=1 --print-column=1 "${rows[@]}" 2>/dev/null) || return 0
  index=${index%%|*}
  [[ -z $index ]] && return 0
  rec=${selected[index - 1]}

  action=$(zenity --list --title="conServers" --width=400 --height=300 \
    --column="Action" "Remote access" "Upload or download" 2>/dev/null) || return 0
  case ${action%%|*} in
    "Remote access")
      connect "$rec"
      ;;
    "Upload or download")
      mode=$(zenity --list --title="Transfer" --column="Mode" "Upload" "Download" 2>/dev/null) || return 0
      case ${mode%%|*} in
        Upload)
          file=$(zenity --file-selection --title="Select the file to upload" 2>/dev/null) || return 0
          dest=$(zenity --entry --text="Remote destination path:" 2>/dev/null) || return 0
          connect_upload "$rec" "$file" "$dest" || { gui_info "Invalid remote path."; return 1; }
          ;;
        Download)
          dest=$(zenity --entry --text="Remote file path to download:" 2>/dev/null) || return 0
          file=$(zenity --file-selection --directory --title="Select the destination directory" 2>/dev/null) || return 0
          connect_download "$rec" "$dest" "$file" || { gui_info "Invalid remote path."; return 1; }
          ;;
        *) return 0 ;;
      esac
      if run_command; then gui_info "Transfer finished."; else gui_info "Transfer failed."; fi
      ;;
  esac
}

# --- main ---------------------------------------------------------------------

main() {
  local gui=false filter="" rec matches=()
  if [[ ${1:-} == sync ]]; then
    shift
    sync_main "$@"
    return
  fi
  while [[ $# -gt 0 ]]; do
    case $1 in
      -g|-gui|--gui|--gui-mode) gui=true ;;
      -h|--help) usage; exit 0 ;;
      -u|--update)
        die "--update was replaced by: $PROGRAM sync"
        ;;
      --) shift; break ;;
      -*) usage >&2; die "unknown option: $1" ;;
      *) [[ -n $filter ]] && die "only one FILTER is allowed"; filter=$1 ;;
    esac
    shift
  done
  if [[ $# -gt 0 ]]; then
    [[ -n $filter || $# -gt 1 ]] && die "only one FILTER is allowed"
    filter=$1
  fi

  [[ -r $CONSERVERS_INVENTORY ]] ||
    die "no inventory at $CONSERVERS_INVENTORY; run: $PROGRAM sync (or $PROGRAM sync --from-file <csv>)"
  config_check_private "$CONSERVERS_INVENTORY" || true

  RECORDS=()
  while IFS= read -r rec; do
    RECORDS+=("$rec")
  done < <(inventory_load "$CONSERVERS_INVENTORY")
  [[ ${#RECORDS[@]} -gt 0 ]] || die "the inventory has no valid servers"

  if [[ -n $filter ]]; then
    while IFS= read -r rec; do
      matches+=("$rec")
    done < <(printf '%s\n' "${RECORDS[@]}" | records_matching "$filter" | records_sort)
    # An exact name wins, so "web1" is not shadowed by "web10".
    for rec in ${matches[@]+"${matches[@]}"}; do
      if [[ $(printf '%s\n' "$rec" | awk -F "$INVENTORY_FS" '{ print tolower($3) }') == \
        "$(printf '%s\n' "$filter" | tr '[:upper:]' '[:lower:]')" ]]; then
        matches=("$rec")
        break
      fi
    done
    case ${#matches[@]} in
      0) die "no server matches \"$filter\"" ;;
      1) connect "${matches[0]}" ;;
      *) tui_servers "${matches[@]}" || true ;;
    esac
  elif [[ $gui == true ]]; then
    gui_main
  else
    tui_main
  fi
}

main "$@"
