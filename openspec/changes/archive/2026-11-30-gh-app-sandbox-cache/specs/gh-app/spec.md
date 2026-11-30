# Spec Delta

## ADDED Requirements

### Requirement: gh's cache moves when it can't be written
When gh's cache directory (`$XDG_CACHE_HOME/gh`, or `~/.cache/gh` when that is unset or empty), or its nearest existing parent, can't be written, `gh-app` SHALL run `gh` with `XDG_CACHE_HOME` set to `${TMPDIR:-/tmp}/gh-app-cache-<uid>`, made with mode 0700 when missing. Otherwise it SHALL leave the variable as it was. `gh-app-token` SHALL always get the caller's value.

Tested by: `gh-app-test.sh`, case (n); in a sandbox, by hand.

#### Scenario: A CI log in a sandboxed session
- **WHEN** a sandboxed session, which can't write `~/.cache/gh`, runs `gh-app run view <id> -R <owner/repo> --log`
- **THEN** `gh` keeps the log's archive under `$TMPDIR/gh-app-cache-<uid>/gh`, prints the log, and exits 0

#### Scenario: A cache that can be written
- **WHEN** `gh-app issue view 5` runs where `~/.cache/gh`, or the `~/.cache` or home directory it would be made in, can be written
- **THEN** `gh` gets `XDG_CACHE_HOME` as the caller had it, set or unset, no directory is made under `TMPDIR`, and nothing is left in the cache directory or its parent

#### Scenario: The caller's own cache directory
- **WHEN** the caller's `XDG_CACHE_HOME` names a directory that can be written
- **THEN** `gh` gets that value unchanged

#### Scenario: The caller's cache directory can't be written
- **WHEN** the caller's `XDG_CACHE_HOME` names a place that can't be written, or is empty while `~/.cache/gh` can't be written
- **THEN** `gh` gets the directory under `TMPDIR`, and `gh-app-token` still gets the caller's value

#### Scenario: A second call
- **WHEN** `gh-app` runs again with the directory under `TMPDIR` already there
- **THEN** `gh` gets the same directory, with what the first call cached still in it

#### Scenario: A new PR
- **WHEN** `gh-app pr create --title t --body b` runs where gh's cache can't be written
- **THEN** every `gh` call it makes gets the directory under `TMPDIR`, and stdout is the PR's URL alone

### Requirement: The replacement cache directory is private
`gh-app` SHALL use the replacement directory only when `TMPDIR` is an absolute path and the directory is a real directory, not a symbolic link, owned by the user, with mode 0700. When it isn't, or can't be created, `gh-app` SHALL leave `XDG_CACHE_HOME` as it was, print one warning on stderr naming both directories, and run `gh` all the same, also with stderr closed or its reader gone: the exit code and stdout SHALL be gh's.

Tested by: `gh-app-test.sh`, case (n).

#### Scenario: A directory open to others
- **WHEN** gh's cache can't be written and `$TMPDIR/gh-app-cache-<uid>` has mode 0755
- **THEN** `gh` gets `XDG_CACHE_HOME` as the caller had it, stderr has a line starting `gh-app: warning:`, and the directory's mode is not changed

#### Scenario: A link, a file, or another user's directory
- **WHEN** gh's cache can't be written and `$TMPDIR/gh-app-cache-<uid>` is a symbolic link to a directory, a regular file, or a directory another user owns
- **THEN** it is not used and nothing is written through it; `gh` runs with a warning on stderr

#### Scenario: Nowhere to make it
- **WHEN** gh's cache can't be written and `TMPDIR` names a directory that doesn't exist, or is a relative path
- **THEN** nothing is created, and `gh` runs with a warning on stderr

#### Scenario: A warning that can't be printed
- **WHEN** gh's cache can't be written, the replacement directory is refused or `TMPDIR` is relative, and stderr is closed or a pipe whose reader has gone
- **THEN** `gh` runs, and `gh-app` exits with gh's code

#### Scenario: gh's own result stands
- **WHEN** the replacement directory is refused and `gh` then exits 1
- **THEN** `gh-app` exits 1 with gh's message and the warning on stderr, and nothing on stdout
