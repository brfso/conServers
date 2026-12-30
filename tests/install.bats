#!/usr/bin/env bats
#
# Tests for install.sh. Installs go to temporary prefixes, and package
# managers are replaced by stubs, so the machine running the tests is not
# changed.
#
# Tests assign variables that are read by the sourced installer, and read
# mode bits with ls because stat flags differ between BSD and GNU.
# Each test changes PATH for itself only.
# shellcheck disable=SC2034,SC2012,SC2030,SC2031
# shellcheck source-path=SCRIPTDIR

bats_require_minimum_version 1.5.0

setup() {
  INSTALLER="$BATS_TEST_DIRNAME/../install.sh"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  unset XDG_CONFIG_HOME
  PREFIX_DIR="$BATS_TEST_TMPDIR/prefix"
  CONF="$HOME/.config/conservers"
  STUBS="$BATS_TEST_TMPDIR/stubs"
  mkdir -p "$STUBS"
  export STUB_LOG="$BATS_TEST_TMPDIR/stub.log"
}

load_installer() {
  # shellcheck source=../install.sh
  source "$BATS_TEST_DIRNAME/../install.sh"
}

# Create a stub command that logs its arguments and exits with $2 (default 0).
stub() {
  # The single quotes are intended: $* and $STUB_LOG expand inside the stub.
  # shellcheck disable=SC2016
  printf '#!/usr/bin/env bash\necho "%s $*" >> "$STUB_LOG"\nexit %s\n' "$1" "${2:-0}" > "$STUBS/$1"
  chmod +x "$STUBS/$1"
}

# Build a PATH holding only the stubs and links to the given real commands.
restricted_path() {
  local cmd
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  for cmd in "$@"; do
    ln -sf "$(command -v "$cmd")" "$BATS_TEST_TMPDIR/bin/$cmd"
  done
  printf '%s\n' "$STUBS:$BATS_TEST_TMPDIR/bin"
}

os_release() {
  printf '%s\n' "$@" > "$BATS_TEST_TMPDIR/os-release"
  INSTALL_OS_RELEASE="$BATS_TEST_TMPDIR/os-release"
}

# --- full install -------------------------------------------------------------

@test "installs the command, libraries and user config into a prefix" {
  run "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  [ "$status" -eq 0 ]
  [ -x "$PREFIX_DIR/bin/conservers" ]
  [ -L "$PREFIX_DIR/bin/conservers.sh" ]
  [ -r "$PREFIX_DIR/share/conservers/lib/inventory.sh" ]
  [ -r "$PREFIX_DIR/share/conservers/lib/sync.sh" ]
  [ -r "$PREFIX_DIR/share/conservers/config.example" ]
  [ -r "$CONF/config" ]
  [[ $output == *"Created config"* ]]
}

@test "the installed command runs from the prefix" {
  "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  run "$PREFIX_DIR/bin/conservers" --help
  [ "$status" -eq 0 ]
  [[ $output == *"Usage: conservers [OPTIONS] [FILTER]"* ]]
  run "$PREFIX_DIR/bin/conservers.sh" --help
  [ "$status" -eq 0 ]
}

@test "the installed command does not depend on the source directory" {
  cp -R "$BATS_TEST_DIRNAME/.." "$BATS_TEST_TMPDIR/src"
  "$BATS_TEST_TMPDIR/src/install.sh" --prefix "$PREFIX_DIR" --no-deps
  rm -rf "$BATS_TEST_TMPDIR/src"
  run "$PREFIX_DIR/bin/conservers" --help
  [ "$status" -eq 0 ]
}

@test "the user config is private and never overwritten" {
  "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  [ "$(ls -ld "$CONF" | cut -c1-10)" = "drwx------" ]
  [ "$(ls -l "$CONF/config" | cut -c1-10)" = "-rw-------" ]
  echo 'CONSERVERS_SHEET_ID="mine"' > "$CONF/config"
  run "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  [ "$status" -eq 0 ]
  [[ $output == *"Keeping existing config"* ]]
  [ "$(cat "$CONF/config")" = 'CONSERVERS_SHEET_ID="mine"' ]
}

@test "running the installer twice keeps a working install" {
  "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  run "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  [ "$status" -eq 0 ]
  run "$PREFIX_DIR/bin/conservers" --help
  [ "$status" -eq 0 ]
}

@test "--user installs into ~/.local and warns when it is not in PATH" {
  run "$INSTALLER" --user --no-deps
  [ "$status" -eq 0 ]
  [ -x "$HOME/.local/bin/conservers" ]
  [[ $output == *"$HOME/.local/bin is not in your PATH"* ]]
}

@test "a relative prefix is resolved against the current directory" {
  cd "$BATS_TEST_TMPDIR"
  run "$INSTALLER" --prefix rel --no-deps
  [ "$status" -eq 0 ]
  [ -x "$BATS_TEST_TMPDIR/rel/bin/conservers" ]
}

@test "--uninstall removes the program and keeps the user config" {
  "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  run "$INSTALLER" --prefix "$PREFIX_DIR" --uninstall
  [ "$status" -eq 0 ]
  [ ! -e "$PREFIX_DIR/bin/conservers" ]
  [ ! -L "$PREFIX_DIR/bin/conservers.sh" ]
  [ ! -e "$PREFIX_DIR/share/conservers" ]
  [ -r "$CONF/config" ]
}

@test "unknown options and a missing prefix value fail" {
  run --separate-stderr "$INSTALLER" --bogus
  [ "$status" -eq 1 ]
  [[ $stderr == *"unknown option: --bogus"* ]]
  run --separate-stderr "$INSTALLER" --prefix
  [ "$status" -eq 1 ]
  [[ $stderr == *"--prefix needs a directory"* ]]
}

# --- dependencies -------------------------------------------------------------

@test "linux_family recognises Debian, Ubuntu and derivatives" {
  load_installer
  os_release 'ID=debian'
  [ "$(linux_family)" = debian ]
  os_release 'ID=ubuntu' 'ID_LIKE=debian'
  [ "$(linux_family)" = debian ]
  os_release 'ID="linuxmint"' 'ID_LIKE="ubuntu debian"'
  [ "$(linux_family)" = debian ]
  os_release 'ID="fedora"'
  [ "$(linux_family)" = fedora ]
  INSTALL_OS_RELEASE="$BATS_TEST_TMPDIR/missing"
  [ "$(linux_family)" = unknown ]
}

@test "debian_packages maps commands to package names once" {
  load_installer
  [ "$(debian_packages "curl ssh scp awk zenity")" = "curl openssh-client mawk zenity" ]
}

@test "missing packages are installed with apt-get on Debian" {
  load_installer
  os_release 'ID=ubuntu' 'ID_LIKE=debian'
  stub apt-get
  # This sudo stub runs its arguments, so the apt-get stub gets called.
  printf '#!/usr/bin/env bash\n"$@"\n' > "$STUBS/sudo"
  chmod +x "$STUBS/sudo"
  REQUIRED_CMDS="bash conservers-test-missing-cmd"
  OPTIONAL_CMDS=""
  PATH="$STUBS:$PATH"
  run install_deps_linux
  [ "$status" -eq 0 ]
  grep -q "apt-get install -y -qq conservers-test-missing-cmd" "$STUB_LOG"
}

@test "nothing is installed when every command is present" {
  load_installer
  stub apt-get
  REQUIRED_CMDS="bash"
  OPTIONAL_CMDS=""
  PATH="$STUBS:$PATH"
  run install_deps_linux
  [ "$status" -eq 0 ]
  [[ $output == *"All dependencies are installed"* ]]
  [ ! -e "$STUB_LOG" ]
}

@test "an unsupported distribution lists what to install" {
  load_installer
  os_release 'ID=fedora'
  REQUIRED_CMDS="bash conservers-test-missing-cmd"
  OPTIONAL_CMDS=""
  run --separate-stderr install_deps_linux
  [ "$status" -eq 1 ]
  [[ $stderr == *"unsupported distribution (fedora)"* ]]
  [[ $stderr == *"conservers-test-missing-cmd"* ]]
}

@test "a missing optional command on an unsupported distribution only warns" {
  load_installer
  os_release 'ID=fedora'
  REQUIRED_CMDS="bash"
  OPTIONAL_CMDS="conservers-test-missing-cmd"
  run --separate-stderr install_deps_linux
  [ "$status" -eq 0 ]
  [[ $stderr == *"optional for GUI mode"* ]]
}

@test "a failed apt-get install of required packages stops the installer" {
  load_installer
  os_release 'ID=debian'
  stub apt-get 100
  printf '#!/usr/bin/env bash\n"$@"\n' > "$STUBS/sudo"
  chmod +x "$STUBS/sudo"
  REQUIRED_CMDS="conservers-test-missing-cmd"
  OPTIONAL_CMDS=""
  PATH="$STUBS:$PATH"
  run --separate-stderr install_deps_linux
  [ "$status" -eq 1 ]
  [[ $stderr == *"could not install required packages"* ]]
}

@test "a failed install of the optional package only warns" {
  load_installer
  os_release 'ID=debian'
  stub apt-get 100
  printf '#!/usr/bin/env bash\n"$@"\n' > "$STUBS/sudo"
  chmod +x "$STUBS/sudo"
  REQUIRED_CMDS="bash"
  OPTIONAL_CMDS="conservers-test-missing-cmd"
  PATH="$STUBS:$PATH"
  run --separate-stderr install_deps_linux
  [ "$status" -eq 0 ]
  [[ $stderr == *"GUI mode will not be available"* ]]
}

@test "the installer stops when a required step fails" {
  mkdir -p "$PREFIX_DIR"
  chmod 500 "$PREFIX_DIR"
  run --separate-stderr env PATH="$(restricted_path bash dirname pwd mkdir cp chmod ln uname id cat sed tr rm)" \
    "$INSTALLER" --prefix "$PREFIX_DIR" --no-deps
  chmod 700 "$PREFIX_DIR"
  [ "$status" -eq 1 ]
  [[ $output != *"Done."* ]]
}
