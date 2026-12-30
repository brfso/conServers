#!/usr/bin/env bash
#
# conServers installer for Linux and macOS.
#
# Installs the command to $PREFIX/bin and its libraries to
# $PREFIX/share/conservers/lib, and creates the user config from the example
# when there is none. Safe to run more than once.

set -o errexit
set -o pipefail
set -o nounset

SRC_DIR=$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PREFIX=/usr/local
INSTALL_DEPS=true
ACTION=install
SUDO=""

# Commands conServers needs, and the optional one for the GUI mode.
REQUIRED_CMDS="bash curl ssh scp awk"
OPTIONAL_CMDS="zenity"

: "${INSTALL_OS_RELEASE:=/etc/os-release}"
: "${INSTALL_SYSTEM:=$(uname -s)}"

usage() {
  cat <<END
Usage: ./install.sh [OPTIONS]

Options:
  --user           Install for the current user only, in ~/.local (no sudo)
  --prefix DIR     Install under DIR (default: /usr/local)
  --no-deps        Do not install missing packages
  --uninstall      Remove conServers (the user config is kept)
  -h, --help       Show this help
END
}

info() { echo "==> $*"; }
warn() { echo "warning: $*" >&2; }
die() { echo "error: $*" >&2; exit 1; }

# Use sudo only when the prefix is not writable by the current user.
setup_privileges() {
  local probe=$PREFIX
  while [[ ! -e $probe ]]; do probe=$(dirname "$probe"); done
  if [[ -w $probe ]]; then
    SUDO=""
  elif command -v sudo >/dev/null; then
    SUDO=sudo
  else
    die "$PREFIX is not writable and sudo is not available; try --user"
  fi
}

priv() {
  if [[ -n $SUDO ]]; then "$SUDO" "$@"; else "$@"; fi
}

missing_commands() {
  local cmd missing=""
  for cmd in $1; do
    command -v "$cmd" >/dev/null || missing="${missing:+$missing }$cmd"
  done
  printf '%s\n' "$missing"
}

# Print the distro family from os-release: "debian" or the raw ID.
linux_family() {
  local id="" id_like=""
  if [[ -r $INSTALL_OS_RELEASE ]]; then
    id=$(sed -n 's/^ID=//p' "$INSTALL_OS_RELEASE" | tr -d "\"'")
    id_like=$(sed -n 's/^ID_LIKE=//p' "$INSTALL_OS_RELEASE" | tr -d "\"'")
  fi
  case " $id $id_like " in
    *" debian "*|*" ubuntu "*) echo debian ;;
    *) echo "${id:-unknown}" ;;
  esac
}

# Map command names to Debian package names.
debian_packages() {
  local cmd pkgs=""
  for cmd in $1; do
    case $cmd in
      ssh|scp) cmd=openssh-client ;;
      awk) cmd=mawk ;;
    esac
    [[ " $pkgs " == *" $cmd "* ]] || pkgs="${pkgs:+$pkgs }$cmd"
  done
  printf '%s\n' "$pkgs"
}

install_deps_linux() {
  local required optional family pkgs
  required=$(missing_commands "$REQUIRED_CMDS")
  optional=$(missing_commands "$OPTIONAL_CMDS")
  [[ -z $required && -z $optional ]] && { info "All dependencies are installed"; return 0; }
  family=$(linux_family)
  if [[ $family != debian ]]; then
    [[ -n $optional ]] && warn "optional for GUI mode, install it with your package manager: $optional"
    [[ -z $required ]] && return 0
    die "unsupported distribution ($family); install these commands and run again: $required"
  fi
  command -v apt-get >/dev/null || die "apt-get not found; install these commands and run again: $required $optional"
  pkgs=$(debian_packages "$required $optional")
  info "Installing packages: $pkgs"
  local apt_sudo=""
  [[ $(id -u) -ne 0 ]] && apt_sudo=sudo
  # Word splitting of $pkgs is intended: it is a list of package names.
  # shellcheck disable=SC2086
  if ! $apt_sudo apt-get update -qq || ! $apt_sudo apt-get install -y -qq $pkgs; then
    if [[ -n $required ]]; then
      die "could not install required packages: $(debian_packages "$required")"
    fi
    warn "could not install $optional; GUI mode will not be available"
  fi
}

install_deps_macos() {
  local required optional
  required=$(missing_commands "$REQUIRED_CMDS")
  [[ -n $required ]] && die "missing commands: $required"
  optional=$(missing_commands "$OPTIONAL_CMDS")
  if [[ -n $optional ]]; then
    if command -v brew >/dev/null; then
      info "Installing $optional with Homebrew"
      # shellcheck disable=SC2086
      brew install $optional || warn "could not install $optional; GUI mode will not be available"
    else
      warn "Homebrew not found; install zenity for GUI mode (https://brew.sh)"
    fi
  fi
}

install_deps() {
  case $INSTALL_SYSTEM in
    Linux) install_deps_linux ;;
    Darwin) install_deps_macos ;;
    *) die "unsupported system: $INSTALL_SYSTEM" ;;
  esac
}

# Create the user config from the example; never overwrite an existing one.
install_user_config() {
  local dir=${XDG_CONFIG_HOME:-$HOME/.config}/conservers
  if [[ $(id -u) -eq 0 && -n ${SUDO_USER:-} ]]; then
    warn "running as root through sudo; run ./install.sh without sudo to create the user config"
    return 0
  fi
  mkdir -p "$dir"
  chmod 700 "$dir"
  if [[ -e $dir/config ]]; then
    info "Keeping existing config: $dir/config"
  else
    cp "$SRC_DIR/examples/config" "$dir/config"
    chmod 600 "$dir/config"
    info "Created config: $dir/config"
  fi
}

# Remove files left by installers before 0.2.0, which always used /usr/local.
remove_legacy() {
  local legacy=/usr/local/bin/getServers.rb
  [[ $PREFIX == /usr/local ]] || return 0
  if [[ -e $legacy ]]; then
    info "Removing legacy $legacy"
    priv rm -f "$legacy" || warn "could not remove $legacy"
  fi
  [[ -e /etc/conservers.config ]] &&
    warn "/etc/conservers.config is from an older version; only its SSH_KEY is still read"
  return 0
}

do_install() {
  local bin=$PREFIX/bin share=$PREFIX/share/conservers
  [[ -r $SRC_DIR/conservers.sh && -d $SRC_DIR/lib ]] || die "run the installer from the conServers source directory"
  [[ $INSTALL_DEPS == true ]] && install_deps
  setup_privileges
  info "Installing to $PREFIX"
  priv mkdir -p "$bin" "$share/lib"
  priv cp "$SRC_DIR"/lib/*.sh "$share/lib/"
  priv cp "$SRC_DIR/examples/config" "$share/config.example"
  priv cp "$SRC_DIR/conservers.sh" "$bin/conservers"
  priv chmod 755 "$bin/conservers"
  priv chmod -R a+rX "$share"
  # Keep the old command name working.
  priv ln -sf conservers "$bin/conservers.sh"
  remove_legacy
  install_user_config
  case ":$PATH:" in
    *":$bin:"*) ;;
    *) warn "$bin is not in your PATH; add it to your shell profile" ;;
  esac
  info "Done. Next steps:"
  echo "  1. Set CONSERVERS_SHEET_ID in ${XDG_CONFIG_HOME:-$HOME/.config}/conservers/config"
  echo "  2. Run: conservers sync"
  echo "  3. Run: conservers"
}

do_uninstall() {
  local bin=$PREFIX/bin share=$PREFIX/share/conservers
  setup_privileges
  info "Removing conServers from $PREFIX"
  priv rm -f "$bin/conservers" "$bin/conservers.sh"
  priv rm -rf "$share"
  info "Kept your config and inventory in ${XDG_CONFIG_HOME:-$HOME/.config}/conservers"
}

main() {
  while [[ $# -gt 0 ]]; do
    case $1 in
      --user) PREFIX=$HOME/.local ;;
      --prefix)
        [[ $# -ge 2 && -n $2 ]] || die "--prefix needs a directory"
        PREFIX=$2
        shift
        ;;
      --no-deps) INSTALL_DEPS=false ;;
      --uninstall) ACTION=uninstall ;;
      -h|--help) usage; exit 0 ;;
      *) usage >&2; die "unknown option: $1" ;;
    esac
    shift
  done
  [[ $PREFIX == /* ]] || PREFIX="$(pwd)/$PREFIX"
  case $ACTION in
    install) do_install ;;
    uninstall) do_uninstall ;;
  esac
}

# Allow sourcing for tests without running the installer.
if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
