# Spec Delta

## ADDED Requirements

### Requirement: The gate runs a session's devenv against a runtime base it can't write
For every fixture under `tests/fixtures`, the gate SHALL run the module's `devenv` wrapper, built from the checkout, with the session marker set and `XDG_RUNTIME_DIR` naming a directory of mode 0555. The step SHALL pass only when the `ci` shell is entered, the command there sees that same `XDG_RUNTIME_DIR`, and its `DEVENV_RUNTIME` is under `<home>/.cache/devenv/run`.

Tested by: the gate itself; the deliberate-failure runs in the change's tasks.

#### Scenario: The wrapper stops overriding
- **WHEN** a change makes the wrapper start the real `devenv` with the caller's `XDG_RUNTIME_DIR` in a session
- **THEN** devenv can't create its runtime dir in the 0555 directory, the `runtime dir` step fails for each fixture, and the gate exits non-zero

#### Scenario: The shell stops restoring
- **WHEN** a change drops the restore from the shell
- **THEN** the command sees `<home>/.cache/devenv/run`, not the 0555 directory, and the step fails

#### Scenario: The base moves
- **WHEN** a change moves the base the wrapper and the shell use, and not the gate's own spelling of it
- **THEN** `DEVENV_RUNTIME` isn't where the step expects it, and the step fails

#### Scenario: Everything in place
- **WHEN** the wrapper overrides and the shell restores
- **THEN** each `runtime dir` step passes, and the 0555 directory is left empty and removed

#### Scenario: Run as root
- **WHEN** the gate runs as root, which a directory's mode doesn't stop
- **THEN** the step still checks both values, though it can no longer tell an override that reached devenv from one that didn't

#### Scenario: CI, where no shell is entered
- **WHEN** the gate runs directly in CI, with only the real `devenv` on `PATH`
- **THEN** the step still runs the wrapper, since it builds it itself and doesn't take it from `PATH`

### Requirement: The runtime dir step checks what a project's enterShell sees
Each fixture SHALL have an `enterShell` fragment with no order that records the `XDG_RUNTIME_DIR` it sees, and the step SHALL fail unless that is the caller's.

Tested by: the gate itself; the deliberate-failure runs in the change's tasks.

#### Scenario: The shell restores too late
- **WHEN** a change gives the restore no order, or orders it last
- **THEN** the fixture's plain `enterShell` fragment sees the override, and the step fails

### Requirement: The runtime dir step reads each value exactly once
The step SHALL read each value from the one line of the shell's output that carries that value's own prefix, and SHALL fail, with a message for each, when there is no such line or more than one.

Tested by: the deliberate-failure runs in the change's tasks.

#### Scenario: A value missing or printed twice
- **WHEN** the shell's output holds none, or more than one, of a value's lines
- **THEN** the step fails with a message saying which of the two it was

### Requirement: The gate builds the wrapper once
The gate SHALL build the wrapper once, before the fixtures' steps. When that fails, every fixture's `runtime dir` step SHALL fail and say that the wrapper failed to build.

Tested by: the deliberate-failure runs in the change's tasks.

#### Scenario: The wrapper doesn't build
- **WHEN** the wrapper's cases fail
- **THEN** both `runtime dir` steps fail naming the build, and the other steps still run

### Requirement: The runtime dir step leaves nothing behind
The step SHALL use a scratch home directory, and SHALL leave nothing, whether it passes or fails, in the temporary directory or the user's `~/.cache/devenv/run`.

Tested by: the deliberate-failure runs in the change's tasks.

#### Scenario: devenv wrote to the caller's directory
- **WHEN** devenv creates its runtime dir in the caller's `XDG_RUNTIME_DIR`
- **THEN** the step says so and fails, and its scratch directory is still removed

## MODIFIED Requirements

### Requirement: The gate runs the same from a session, a terminal and CI
The gate SHALL take its tools from the nixpkgs revision `devenv.lock` pins rather than from `PATH`, and SHALL NOT need to write the shell's generated files, so it gives the same result inside a sandboxed Claude Code session, in a terminal and in CI.

Tested by: the session run in the change's tasks.

#### Scenario: Fresh worktree in a session
- **WHEN** a session runs `devenv shell --quiet -- scripts/check.sh` in a new worktree where the shell's git-hooks install and file tasks fail
- **THEN** the gate's checks run and its result reflects only the checks

#### Scenario: No tools on PATH
- **WHEN** the gate runs with only `nix`, `devenv`, `git` and a POSIX userland on `PATH`
- **THEN** every check runs

#### Scenario: Runtime dirs in a new worktree
- **WHEN** a sandboxed session runs `devenv shell --quiet -- scripts/check.sh` in a new worktree, where neither the worktree nor any fixture in it has a runtime dir yet
- **THEN** every `devenv` the gate runs, in the worktree and in each fixture, creates its runtime dir under `<home>/.cache/devenv/run`, and no check fails on the sandbox
