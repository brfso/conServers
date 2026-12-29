#!/usr/bin/env bats
#
# Unit tests for lib/config.sh. Every test runs with a temporary HOME.
#
# Tests assign CONSERVERS_* variables that are read by the sourced library,
# and pass literal tildes on purpose.
# shellcheck disable=SC2034,SC2088
# shellcheck source-path=SCRIPTDIR

bats_require_minimum_version 1.5.0

setup() {
  # shellcheck source=../lib/config.sh
  source "$BATS_TEST_DIRNAME/../lib/config.sh"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  unset XDG_CONFIG_HOME SSH_KEY CONSERVERS_CONFIG CONSERVERS_INVENTORY \
    CONSERVERS_KEYS_FILE CONSERVERS_SSH_KEY
  CONSERVERS_SYSTEM_CONFIG="$BATS_TEST_TMPDIR/etc/conservers.config"
  CONF_DIR="$HOME/.config/conservers"
}

write_config() {
  mkdir -p "$(dirname "$1")"
  cat > "$1"
}

# --- expand_home ------------------------------------------------------------

@test "expand_home expands a leading tilde only" {
  [ "$(expand_home "~")" = "$HOME" ]
  [ "$(expand_home "~/.ssh/id_rsa")" = "$HOME/.ssh/id_rsa" ]
  [ "$(expand_home "/opt/keys/~/x")" = "/opt/keys/~/x" ]
  [ "$(expand_home "relative/key")" = "relative/key" ]
}

# --- config_load ------------------------------------------------------------

@test "config_load sets defaults without any config file" {
  config_load
  [ "$CONSERVERS_INVENTORY" = "$CONF_DIR/servers.csv" ]
  [ "$CONSERVERS_KEYS_FILE" = "$CONF_DIR/keys" ]
  [ "$CONSERVERS_SSH_KEY" = "$HOME/.ssh/id_rsa" ]
}

@test "config_load honours XDG_CONFIG_HOME" {
  XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
  config_load
  [ "$CONSERVERS_INVENTORY" = "$BATS_TEST_TMPDIR/xdg/conservers/servers.csv" ]
}

@test "config_load reads the user config and expands tildes" {
  write_config "$CONF_DIR/config" <<'EOF'
CONSERVERS_INVENTORY="~/inventory/servers.csv"
CONSERVERS_SSH_KEY="~/.ssh/work.pem"
EOF
  config_load
  [ "$CONSERVERS_INVENTORY" = "$HOME/inventory/servers.csv" ]
  [ "$CONSERVERS_SSH_KEY" = "$HOME/.ssh/work.pem" ]
}

@test "config_load prefers the user config over the system config" {
  write_config "$CONF_DIR/config" <<'EOF'
CONSERVERS_SSH_KEY=/keys/user.pem
EOF
  write_config "$CONSERVERS_SYSTEM_CONFIG" <<'EOF'
CONSERVERS_SSH_KEY=/keys/system.pem
EOF
  config_load
  [ "$CONSERVERS_SSH_KEY" = "/keys/user.pem" ]
}

@test "config_load falls back to the system config" {
  write_config "$CONSERVERS_SYSTEM_CONFIG" <<'EOF'
CONSERVERS_SSH_KEY=/keys/system.pem
EOF
  config_load
  [ "$CONSERVERS_SSH_KEY" = "/keys/system.pem" ]
}

@test "config_load maps the legacy SSH_KEY setting" {
  write_config "$CONSERVERS_SYSTEM_CONFIG" <<'EOF'
SSH_KEY="$HOME/.ssh/legacy_rsa"
EOF
  config_load
  [ "$CONSERVERS_SSH_KEY" = "$HOME/.ssh/legacy_rsa" ]
}

# --- config_key_for ---------------------------------------------------------

@test "config_key_for prefers the key from the inventory row" {
  CONSERVERS_KEYS_FILE="$BATS_TEST_TMPDIR/keys"
  echo "ops@acme-cloud.example /keys/acme.pem" > "$CONSERVERS_KEYS_FILE"
  CONSERVERS_SSH_KEY=/keys/default.pem
  [ "$(config_key_for ops@acme-cloud.example "~/.ssh/row.pem")" = "$HOME/.ssh/row.pem" ]
}

@test "config_key_for uses the keys file entry for the cloud account" {
  CONSERVERS_KEYS_FILE="$BATS_TEST_TMPDIR/keys"
  cat > "$CONSERVERS_KEYS_FILE" <<'EOF'
# comment
ops@acme-cloud.example   ~/.ssh/acme.pem

dev@globex.example	/keys/globex key.pem
EOF
  CONSERVERS_SSH_KEY=/keys/default.pem
  [ "$(config_key_for ops@acme-cloud.example "")" = "$HOME/.ssh/acme.pem" ]
  [ "$(config_key_for dev@globex.example "")" = "/keys/globex key.pem" ]
}

@test "config_key_for matches the cloud account exactly" {
  CONSERVERS_KEYS_FILE="$BATS_TEST_TMPDIR/keys"
  echo "ops@acme-cloud.example.org /keys/other.pem" > "$CONSERVERS_KEYS_FILE"
  CONSERVERS_SSH_KEY=/keys/default.pem
  [ "$(config_key_for ops@acme-cloud.example "")" = "/keys/default.pem" ]
}

@test "config_key_for falls back to CONSERVERS_SSH_KEY" {
  CONSERVERS_KEYS_FILE="$BATS_TEST_TMPDIR/does-not-exist"
  CONSERVERS_SSH_KEY=/keys/default.pem
  [ "$(config_key_for ops@acme-cloud.example "")" = "/keys/default.pem" ]
  [ "$(config_key_for "" "")" = "/keys/default.pem" ]
}

# --- config_check_private ---------------------------------------------------

@test "config_check_private accepts owner-only files" {
  touch "$BATS_TEST_TMPDIR/servers.csv"
  chmod 600 "$BATS_TEST_TMPDIR/servers.csv"
  run --separate-stderr config_check_private "$BATS_TEST_TMPDIR/servers.csv"
  [ "$status" -eq 0 ]
  [ -z "$stderr" ]
}

@test "config_check_private warns about files other users can read" {
  touch "$BATS_TEST_TMPDIR/servers.csv"
  chmod 644 "$BATS_TEST_TMPDIR/servers.csv"
  run --separate-stderr config_check_private "$BATS_TEST_TMPDIR/servers.csv"
  [ "$status" -eq 1 ]
  [[ $stderr == *"chmod 600"* ]]
}

@test "config_check_private ignores missing files" {
  run config_check_private "$BATS_TEST_TMPDIR/does-not-exist"
  [ "$status" -eq 0 ]
}
