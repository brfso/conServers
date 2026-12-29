# conServers.sh
Script used to list servers from `HTML` page.

## How it's works
This is script list all server from html page with table (<td>) and automatc connect in selected server.

## Requirements

1. Linux or MacOSX
2. Ruby with bundle (gem install bundle)
2. SSH RSA Key to connect on Server
3. HTML Page with table (Company | Hostname or ip Address| user| port | alias )
	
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

1. Set SSH Key in SSH_KEY in /etc/conservers.config
2. Configure Page to connect (url) in /etc/conservers.config
3. Execute conServers.sh

`$ conservers.sh`
		
### To Update Server List	
To update server list from html page, execute with option `-u` or `--update`

```bash
$ conserver.sh --update
```

### Help and Troubleshoot
For help, usage: 
```
$ conserver.sh -h
Usage:  conserver [OPTIONS]

conServer

Options:
 -u,   --update        Update Server List
 -gm, --gui-mode      Use GUI Mode
 -h,   --help          Displays usage info
```

For troubleshoot use:
```
$ bash -x conserver.sh [option]
```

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
shellcheck -x lib/*.sh tests/*.bats examples/config
```

Test fixtures must contain fictitious data only.

See [CONTRIBUTING.md](CONTRIBUTING.md) for the branch and pull request workflow.

## toDO
To view,  report bug or request new features, use: https://github.com/brfso/conServers/issues
