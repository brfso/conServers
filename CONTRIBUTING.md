# Contributing to conServers

## Workflow

1. Pick or open an issue. Every change starts from an issue.
2. Create a branch from an up-to-date `master`:

   | Type | Branch name |
   | --- | --- |
   | New feature or improvement | `feature/<issue>-<slug>` |
   | Bug fix | `fix/<issue>-<slug>` |
   | Documentation or project process | `docs/<issue>-<slug>` |

   Example: `fix/30-linux-installer`.
3. Commit, push the branch and open one pull request per issue against `master`.
4. Reference the issue in the pull request description. Use `Closes #<issue>` when the pull request completes it, or `Part of #<issue>` when it does not.
5. Wait for CI to pass and for a review, then merge with **Squash and merge** to keep the `master` history linear.

Direct pushes to `master` are not allowed.

## Commit messages

- Write them in English, in the imperative mood: `Add sync command`, not `Added sync command`.
- Keep the subject line at 72 characters or fewer, with no trailing period.
- Use the body to explain why the change was made, not only what changed.

## Language and style

- Code, comments, commit messages, issues and pull requests are written in English.
- No emojis anywhere: code, documentation, commit messages, issues, pull requests and review comments.
- Shell scripts must pass `shellcheck` and stay compatible with bash 3.2 and BSD tools, because macOS still ships them.

## Sensitive data

The repository is public. Never commit or paste into issues or pull requests:

- inventory files or spreadsheet exports
- spreadsheet IDs or URLs
- client names, cloud account names, hostnames or IP addresses
- passwords, tokens, SSH keys or any other credentials

Use fictitious examples instead: clients such as `ACME` or `Globex`, domains under `example.com` or `.example`, and addresses from the documentation ranges `192.0.2.0/24`, `198.51.100.0/24` and `203.0.113.0/24`.

## Tests

Run these before opening a pull request:

```
bats tests/
shellcheck -x conservers.sh install.sh lib/*.sh tests/*.bats examples/config
```

CI runs the same checks on Linux and macOS for every pull request. Test fixtures must contain fictitious data only.

## Releases

1. Make sure `master` is green.
2. Update `CHANGELOG.md` and the version string in the script (both introduced by #24).
3. Create an annotated tag: `git tag -a vX.Y.Z -m "vX.Y.Z"`.
4. Push the tag and publish a GitHub release from it.

Versions follow [Semantic Versioning](https://semver.org/).
