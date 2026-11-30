# session-runtime-dir Specification

## Purpose

Where devenv keeps its per-checkout runtime dir when a Claude Code session runs it, so a sandboxed session's first `devenv shell` in any checkout or worktree works with no manual step. The override is confined to devenv itself: everything else a session runs keeps the real `XDG_RUNTIME_DIR` (#163).

## Requirements

### Requirement: A session's devenv gets a runtime base the sandbox can write
The developer shell SHALL put a `devenv` command on `PATH` ahead of the developer's own. In a session (the module's session test, generated-files) it SHALL start the real `devenv` with `XDG_RUNTIME_DIR` set to `<home>/.cache/devenv/run`, whatever the caller's value. With `HOME` unset or empty it SHALL start the real `devenv` unchanged.

Tested by: `packages/devenv-wrapper-test.sh` at build, with a stand-in `devenv`; the gate's `runtime dir` steps; the change's live verification.

#### Scenario: A new harness worktree's first shell
- **WHEN** a sandboxed session on Linux, whose `XDG_RUNTIME_DIR` is `/run/user/1000`, runs `devenv shell --quiet -- true` for the first time in a worktree made with EnterWorktree
- **THEN** devenv creates `<home>/.cache/devenv/run/devenv-<hash>`, nothing is created under `/run/user/1000`, and the command exits 0

#### Scenario: An isolated subagent's worktree
- **WHEN** a subagent started with `isolation: worktree` runs `devenv shell --quiet -- true` as its first command
- **THEN** it exits 0 on the first try, with no `XDG_RUNTIME_DIR=` prefix on the command

#### Scenario: The variable is unset
- **WHEN** a session whose environment has no `XDG_RUNTIME_DIR` runs `devenv shell --quiet -- true`
- **THEN** the real `devenv` gets `XDG_RUNTIME_DIR=<home>/.cache/devenv/run` and creates nothing under `/tmp`

#### Scenario: A session the claude wrapper didn't start
- **WHEN** a session with `CLAUDECODE` set and no `COLDLOGIC_DEVENV_SESSION` runs `devenv` through the wrapper
- **THEN** the real `devenv` gets the override all the same

#### Scenario: No home directory
- **WHEN** a session runs `devenv` through the wrapper with `HOME` unset
- **THEN** the real `devenv` starts with `XDG_RUNTIME_DIR` as the caller had it, and no variable of the wrapper's records an original

### Requirement: A command behind devenv shell sees the session's own runtime dir
Every shell the module evaluates, on any profile, SHALL put the caller's `XDG_RUNTIME_DIR` back before it runs a command: set, empty or unset, as the caller had it. It SHALL do so only where the wrapper recorded an original and the variable still holds the override, SHALL print nothing, and SHALL leave no record behind. `DEVENV_RUNTIME` SHALL keep naming the dir devenv made.

Tested by: `packages/devenv-wrapper-test.sh` at build; the gate's `runtime dir` steps.

#### Scenario: The user bus and Rex
- **WHEN** a session whose `XDG_RUNTIME_DIR` is `/run/user/1000` runs `devenv shell --quiet -- printenv XDG_RUNTIME_DIR`
- **THEN** it prints `/run/user/1000`, so a command there finds `/run/user/1000/bus` and `/run/user/1000/rex/server.sock` as it would outside devenv

#### Scenario: Unset before, unset after
- **WHEN** a session with no `XDG_RUNTIME_DIR` runs a command behind `devenv shell --`
- **THEN** the command's environment has no `XDG_RUNTIME_DIR`

#### Scenario: Empty before, empty after
- **WHEN** a session with `XDG_RUNTIME_DIR` set to the empty string runs a command behind `devenv shell --`
- **THEN** the command's `XDG_RUNTIME_DIR` is set and empty

#### Scenario: The ci profile
- **WHEN** a session runs `devenv --profile ci shell --quiet -- printenv XDG_RUNTIME_DIR` in a project whose `ci` profile holds none of the developer profile's packages
- **THEN** it prints the session's own value

#### Scenario: Where devenv's dir is
- **WHEN** a session runs `devenv shell --quiet -- printenv DEVENV_RUNTIME`
- **THEN** it prints a path under `<home>/.cache/devenv/run`

#### Scenario: A shell the wrapper didn't start
- **WHEN** a shell is entered with no recorded original, from a terminal or through direnv
- **THEN** `XDG_RUNTIME_DIR` is left exactly as it was, and nothing is printed

#### Scenario: A stale record
- **WHEN** a shell is entered with a recorded original in its environment and an `XDG_RUNTIME_DIR` that isn't the override
- **THEN** `XDG_RUNTIME_DIR` is left as it is, and the record doesn't reach the command

### Requirement: The session's value is back before a project's own enterShell
The shell's restore SHALL run after every `mkBefore` `enterShell` fragment (order 500), devenv's own among them, which makes the runtime dir, and before every fragment ordered after it (501), a plain one (1000) included.

Tested by: the gate's `runtime dir` steps, for a plain fragment.

#### Scenario: A project's own enterShell
- **WHEN** a project defines `enterShell` with no order, and a session enters its shell
- **THEN** that fragment sees the session's own `XDG_RUNTIME_DIR`

### Requirement: A nested devenv keeps the true original
A `devenv` run from inside a shell SHALL go through the wrapper again. The wrapper SHALL record the caller's value as the original, except when that value already is the override and a well-formed record exists, in which case it SHALL keep the record. The override SHALL never be recorded as the original over a record that names another value.

Tested by: `packages/devenv-wrapper-test.sh` at build.

#### Scenario: The gate's nested shells
- **WHEN** a session runs `devenv shell --quiet -- scripts/check.sh`, and the gate runs `devenv --profile ci shell --quiet -- <command>` in a fixture
- **THEN** the inner `devenv` gets the override, and `<command>` sees the session's own `XDG_RUNTIME_DIR`, not `<home>/.cache/devenv/run`

#### Scenario: A shell that didn't restore
- **WHEN** a wrapped `devenv` enters the shell of a project on an older module, which restores nothing, and a command there runs `devenv` through the wrapper again
- **THEN** the record still names the session's own value

#### Scenario: A value changed since the record
- **WHEN** the wrapper runs with a record naming `/a` and `XDG_RUNTIME_DIR=/b`
- **THEN** the record it passes on names `/b`

#### Scenario: The override was the caller's own value
- **WHEN** a session whose environment already has `XDG_RUNTIME_DIR=<home>/.cache/devenv/run` and no record, as on a host whose login session exports it, runs `devenv shell --quiet -- printenv XDG_RUNTIME_DIR`
- **THEN** it prints `<home>/.cache/devenv/run`

#### Scenario: A record that can't be read
- **WHEN** the wrapper runs with a record that is neither `unset` nor `set:` followed by a value
- **THEN** it records the caller's current value in its place

### Requirement: Outside a session the wrapper changes nothing devenv reads
Outside a session the wrapper SHALL start the real `devenv` with `XDG_RUNTIME_DIR` as the caller had it, set, empty or unset, SHALL record no original, and SHALL create or change no directory. The `claude` wrapper's refresh before a session starts, which clears the session variables, SHALL count as outside one.

Tested by: `packages/devenv-wrapper-test.sh` at build.

#### Scenario: A terminal
- **WHEN** a developer on Linux runs `devenv shell` from a terminal, with neither session variable set
- **THEN** devenv's runtime dir is `/run/user/<uid>/devenv-<hash>`, as without the wrapper

#### Scenario: The claude wrapper's refresh
- **WHEN** a developer runs `claude` from the devenv shell and its refresh runs `devenv --quiet tasks run devenv:files`
- **THEN** the real `devenv` gets the terminal's `XDG_RUNTIME_DIR`, and the generated files are refreshed as before

#### Scenario: Nothing made
- **WHEN** the wrapper runs outside a session on a machine with no `<home>/.cache/devenv/run`
- **THEN** that directory still doesn't exist afterwards

### Requirement: The wrapper finds the real devenv without running itself
The wrapper SHALL start the first executable `devenv` on `PATH` that is neither itself, however often or through whatever link its directory is listed, nor a wrapper already run in this chain of calls. It SHALL skip an empty `PATH` entry. With none, it SHALL exit 127 with a message and start nothing. The real one SHALL be the developer's own, never one the module builds.

Tested by: `packages/devenv-wrapper-test.sh` at build.

#### Scenario: Its directory is on PATH twice
- **WHEN** the wrapper's directory is listed twice before the real `devenv`'s, once by its store path and once through a profile's link
- **THEN** the real `devenv` starts once, and the wrapper doesn't run itself

#### Scenario: Two module versions' wrappers
- **WHEN** `PATH` lists one module version's wrapper, then another's, then the real `devenv`, in either order
- **THEN** each wrapper runs at most once, the real `devenv` starts once, and in a session it gets the override with the session's own value recorded

#### Scenario: No devenv
- **WHEN** the only `devenv` on `PATH` is the wrapper
- **THEN** it exits 127 and says no devenv was found behind it

#### Scenario: A nested call after two wrappers
- **WHEN** a command inside a shell that two wrappers started runs `devenv` again
- **THEN** the real `devenv` starts, with no loop

### Requirement: The wrapper passes the invocation through unchanged
The wrapper SHALL start the real `devenv` with the same arguments, each as given, in the same working directory, with the same standard streams, and SHALL be replaced by it, so the exit code and signals are devenv's. It SHALL add nothing to `PATH`, SHALL print nothing of its own on a path that starts devenv with the override or outside a session, and SHALL set only `XDG_RUNTIME_DIR`, the record of the original and its record of wrappers run.

Tested by: `packages/devenv-wrapper-test.sh` at build.

#### Scenario: Arguments
- **WHEN** a session runs `devenv shell --quiet -- printf '%s\n' 'a b' '' '*'`
- **THEN** the real `devenv` gets exactly those arguments

#### Scenario: Exit code and output
- **WHEN** the real `devenv` writes to stdout and stderr and exits 7
- **THEN** the command's stdout and stderr hold only what devenv wrote, and it exits 7

#### Scenario: A project's own tooling
- **WHEN** a script in a project runs `devenv build shell` or `devenv tasks run <task>` from a terminal shell
- **THEN** it gets the result the real `devenv` gives, with the same `PATH`

### Requirement: The runtime base is a private directory
In a session, before it starts the real `devenv`, the wrapper SHALL make `<home>/.cache/devenv/run` if it is missing, with mode 0700, and SHALL set that mode on an existing one. Where the path exists and is a symbolic link, is not a directory, or is not owned by the user, it SHALL NOT use it: it SHALL say so in one line on stderr and start the real `devenv` unchanged.

Tested by: `packages/devenv-wrapper-test.sh` at build.

#### Scenario: A first run
- **WHEN** the wrapper runs in a session and the base doesn't exist
- **THEN** the base exists with mode 0700 when the real `devenv` starts

#### Scenario: A base made by an older version
- **WHEN** the base exists with mode 0755, as devenv made it under #69
- **THEN** its mode is 0700 when the real `devenv` starts

#### Scenario: A link in its place
- **WHEN** the base is a symbolic link to another directory
- **THEN** the real `devenv` starts with the caller's `XDG_RUNTIME_DIR`, no original is recorded, and stderr has one `coldlogic:` line naming the path

### Requirement: The base exists before a session's first command
Outside the sandbox, the `claude` wrapper SHALL make the base, with mode 0700, before the refresh that precedes a session, and the `SessionStart` hook SHALL make it too, since on Linux the sandbox's write entry for a missing path has no effect.

Tested by: `packages/claude-wrapper-test.sh` and `packages/session-env-test.sh` at build; the change's live verification, for the order of the hook and the sandbox.

#### Scenario: A fresh machine, through the claude wrapper
- **WHEN** a developer with no `~/.cache/devenv` runs `claude` from the devenv shell, in a devenv project
- **THEN** `<home>/.cache/devenv/run` exists with mode 0700 before the refresh and before Claude Code starts

#### Scenario: A fresh machine, without the wrapper
- **WHEN** a session the wrapper didn't start runs the hook, with no `~/.cache/devenv`
- **THEN** `<home>/.cache/devenv/run` exists with mode 0700 when the hook ends

#### Scenario: Inside a session
- **WHEN** `claude` runs through the wrapper inside a session, for a command that starts none, or outside a devenv project
- **THEN** the wrapper makes no directory

### Requirement: Making the base never gets in the way of a launch
The `claude` wrapper and the hook SHALL set mode 0700 on an existing base, SHALL leave alone one that is a link, not a directory or another user's, and SHALL print nothing for it, nor fail or stop a launch.

Tested by: `packages/claude-wrapper-test.sh` and `packages/session-env-test.sh` at build.

#### Scenario: A base they don't use
- **WHEN** the base is a link to a directory, or a file
- **THEN** neither it nor the link's target changes, and nothing is printed

#### Scenario: Making it fails
- **WHEN** the `mkdir` or `chmod` fails, is missing or, in the hook, hangs
- **THEN** nothing is printed, the hook still writes its line and exits 0 within 4 seconds, and the wrapper still starts Claude Code

### Requirement: A session gets the wrapper on PATH however it was launched
The developer profile SHALL register a `SessionStart` hook, on every source, that appends to `CLAUDE_ENV_FILE` one line putting the wrapper's directory first on `PATH` unless it is already listed. The hook SHALL keep what other hooks wrote, SHALL NOT add its line twice to one file, SHALL print nothing on either stream, and SHALL exit 0 whatever happens.

Tested by: `packages/session-env-test.sh` at build; the change's live verification, for what Claude Code does with the file.

#### Scenario: A session launched from a plain terminal
- **WHEN** a developer starts Claude Code outside the devenv shell in a project whose settings are generated, and the session's first Bash command is `command -v devenv`
- **THEN** it prints the wrapper's path

#### Scenario: Resume, clear and compact
- **WHEN** the hook runs again in the same session, with `CLAUDE_ENV_FILE` naming a file that already holds its line
- **THEN** the file is unchanged

#### Scenario: Another hook's lines
- **WHEN** `CLAUDE_ENV_FILE` already holds lines another hook wrote
- **THEN** they are all still there, in order, with the hook's line after them

#### Scenario: The line runs before every command
- **WHEN** the file's contents are run twice in one shell
- **THEN** `PATH` lists the wrapper's directory once, first

#### Scenario: No file to write
- **WHEN** `CLAUDE_ENV_FILE` is unset or empty, or names a path that can't be written
- **THEN** the hook exits 0 with nothing on stdout or stderr, and the session starts

#### Scenario: A session launched from the devenv shell
- **WHEN** a session whose `PATH` already has the wrapper through the shell's profile also gets the hook's line
- **THEN** `devenv` still starts the real one once, as in "Its directory is on PATH twice"

### Requirement: Evaluation fails when the wiring is lost
The developer profile's evaluation SHALL fail when the `devenv` wrapper is not among the shell's packages, and when the generated Claude Code settings hold the path of devenv's runtime dir, which would make a session's evaluation of them differ from a terminal's.

Tested by: Nix assertions, in the gate's shell and fixture builds; the deliberate-failure runs in the change's tasks.

#### Scenario: The wrapper leaves the packages
- **WHEN** a change drops the wrapper from the developer profile's packages
- **THEN** the shell's evaluation fails with a message naming #163, and the gate exits non-zero

#### Scenario: Settings that name the runtime dir
- **WHEN** a change makes a hook command or setting hold `config.devenv.runtime`
- **THEN** the shell's evaluation fails, since a session would then report its settings link as stale on every shell
