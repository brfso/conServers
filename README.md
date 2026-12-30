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
The `install.sh` should be used to install `conServers` and requirements. 
```
cd ~/
wget https://github.com/brfso/conServers/archive/master.zip
unzip conServers-master.zip
cd $PWD/conServers-master/
./install.sh
```
	
## How to Use

1. Save the spreadsheet as CSV to `~/.config/conservers/servers.csv` and run `chmod 600` on it (see [Inventory](#inventory)).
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

`--update` was removed in 0.2.0 together with the HTML page source. A `sync` command that downloads the spreadsheet is planned.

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

## Development

Unit tests use [bats-core](https://github.com/bats-core/bats-core) and run on every pull request through GitHub Actions on Linux and macOS.

```
brew install bats-core shellcheck   # or: sudo apt-get install bats shellcheck
bats tests/
shellcheck -x conservers.sh lib/*.sh tests/*.bats examples/config
```

Test fixtures must contain fictitious data only.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the branch and pull request workflow.

## toDO
To view,  report bug or request new features, use: https://github.com/brfso/conServers/issues
