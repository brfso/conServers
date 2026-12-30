# conServers.sh
Pick a server from a local inventory and connect to it with ssh.

## How it works
The inventory is a CSV export of the team spreadsheet. conServers groups the servers by client, shows a menu (terminal or zenity) and opens an ssh session, or copies files with scp, using the right user, port and SSH key.

## Requirements

1. Linux or MacOSX
2. bash, ssh and scp; zenity for the graphical menu
3. SSH keys for the servers
4. The inventory CSV (see [Inventory](#inventory))
	
## How to Install

```
git clone https://github.com/brfso/conServers.git
cd conServers
./install.sh
```

The installer:

- installs missing dependencies (`curl`, `openssh-client`, and optionally `zenity`) with `apt-get` on Debian and Ubuntu, or `zenity` with Homebrew on macOS. On other distributions it lists what to install by hand.
- installs `conservers` to `/usr/local/bin` and its libraries to `/usr/local/share/conservers`, using `sudo` only when needed. `conservers.sh` stays available as an alias.
- creates `~/.config/conservers/config` from the example, and never overwrites an existing one.

It is safe to run again to upgrade. Run it as your user, not with `sudo`, so the user config goes to your home directory.

Options:

```
--user           Install for the current user only, in ~/.local (no sudo)
--prefix DIR     Install under DIR (default: /usr/local)
--no-deps        Do not install missing packages
--uninstall      Remove conServers (the user config is kept)
```

## How to Use

1. Get the inventory with `conservers.sh sync` (see [Syncing the inventory](#syncing-the-inventory)).
2. Optionally map SSH keys per cloud account in `~/.config/conservers/keys`.
3. Run the command:

```
$ conservers.sh            # pick a client, then a server
$ conservers.sh front      # only servers whose name contains "front"
$ conservers.sh web1       # connect right away when a server is named exactly "web1"
$ conservers.sh --gui      # graphical menu, requires zenity
```

After an ssh session ends, the server menu comes back; choose `Back` or `Quit` to leave it.

Options:

```
-g, --gui     Use the graphical interface (requires zenity)
-h, --help    Show this help
```

Commands:

```
sync [--from-file FILE]   Update the inventory from the spreadsheet
```

`--update` and the HTML page source were replaced by `sync` in 0.2.0. Use `conservers.sh -- sync` to filter servers by the text "sync".

To print the ssh or scp command instead of running it, set `CONSERVERS_DRY_RUN=1`.

## Inventory

Starting with 0.2.0, servers come from a local CSV file in the layout of the team spreadsheet:

| Column | Required | Description |
| --- | --- | --- |
| `Conta nuvem` | yes | Cloud account, used to pick the SSH key |
| `Nome do servidor` | yes | Server name shown in the menu |
| `cliente` | yes | Client, used to group servers |
| `env` | yes | Environment: `PRD`, `QAS` or `DEV` |
| `user` | yes | SSH user |
| `Endereço` | yes | IPv4, IPv6 or hostname |
| `port` | no | SSH port, 22 when absent or empty |
| `ssh_key` | no | SSH key for this server |

Columns are matched by header name, in any order, and the names can be changed in the config. Rows with invalid values are skipped with a warning that shows only the line number.

Files, all under `~/.config/conservers/` (see `examples/`):

- `servers.csv`: the inventory. It must not be readable by other users: `chmod 600 servers.csv`.
- `config`: optional settings, see `examples/config`.
- `keys`: optional SSH key per cloud account, one `<account> <key path>` pair per line.

The SSH key for a server comes from its `ssh_key` column, then from the `keys` file, then from `CONSERVERS_SSH_KEY` (default `~/.ssh/id_rsa`).

The inventory holds client data, so never commit it: `.gitignore` excludes every `*.csv` except the fictitious examples and test fixtures.

## Syncing the inventory

`conservers.sh sync` downloads the spreadsheet as CSV, validates it and replaces `~/.config/conservers/servers.csv` (mode 600). If the download or the validation fails, the current inventory is kept.

The spreadsheet stays private. The download uses your own Google account through the Google Cloud CLI:

1. Install the [Google Cloud CLI](https://cloud.google.com/sdk/docs/install) (`brew install --cask google-cloud-sdk` on macOS).
2. Sign in with Drive access: `gcloud auth login --enable-gdrive-access`
3. Copy the IDs from the spreadsheet URL, `https://docs.google.com/spreadsheets/d/<SHEET_ID>/edit#gid=<SHEET_GID>`, into `~/.config/conservers/config`:

   ```
   CONSERVERS_SHEET_ID="<SHEET_ID>"
   CONSERVERS_SHEET_GID=<SHEET_GID>
   ```

4. Run `conservers.sh sync`.

To use another way of getting a token, set `CONSERVERS_TOKEN_COMMAND` to any command that prints a Google access token with Drive read access.

Without the Google Cloud CLI, save the sheet as CSV from the browser (File > Download > Comma-separated values) and import it:

```
$ conservers.sh sync --from-file ~/Downloads/<file>.csv
```

Publish-to-web links and API keys are not supported, because anyone with the link could read the inventory.

## Development

Unit tests use [bats-core](https://github.com/bats-core/bats-core) and run on every pull request through GitHub Actions on Linux and macOS.

```
brew install bats-core shellcheck   # or: sudo apt-get install bats shellcheck
bats tests/
shellcheck -x conservers.sh install.sh lib/*.sh tests/*.bats examples/config
```

Test fixtures must contain fictitious data only.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the branch and pull request workflow.

## toDO
To view,  report bug or request new features, use: https://github.com/brfso/conServers/issues
