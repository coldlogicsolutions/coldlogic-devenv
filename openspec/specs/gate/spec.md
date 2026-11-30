# gate Specification

## Purpose
`scripts/check.sh` is the one gate this repository's changes pass before a commit and before a merge: it runs the module's tests, formatters, linters, spec validation and builds, locally and in PR CI.

## Requirements

### Requirement: The gate runs every check and reports each
`scripts/check.sh` SHALL run each of its checks even when an earlier one fails, SHALL print a summary naming every check and whether it passed, and SHALL exit non-zero when any check failed and zero only when all passed.

Tested by: the deliberate-failure run in the change's tasks.

#### Scenario: One check fails
- **WHEN** a `.nix` file is misformatted and every other check passes
- **THEN** the gate still runs the later checks, its summary marks the formatting check failed and the rest passed, and it exits non-zero

#### Scenario: Everything passes
- **WHEN** every check passes
- **THEN** the summary marks each check passed and the gate exits 0

### Requirement: The gate checks sources, scripts and specs
The gate SHALL run the guard's test cases, check every tracked `.nix` file's formatting with the formatter the nixfmt hook uses, run shellcheck over `packages/*.sh` and `scripts/*.sh`, and run `openspec validate --all --strict`. It SHALL also run the adoption script in a fresh git repository and check, with the same formatter, every `.nix` file the script creates there.

Tested by: the gate itself, and for the adoption check the deliberate-failure run in the change's tasks.

#### Scenario: A shellcheck finding
- **WHEN** a script under `scripts/` has a shellcheck finding
- **THEN** the shellcheck check fails and the gate exits non-zero

#### Scenario: An invalid spec
- **WHEN** a change's delta spec has a requirement without a scenario
- **THEN** the OpenSpec check fails

#### Scenario: The adoption script writes a misformatted Nix file
- **WHEN** a change makes `scripts/adopt.sh` create a `devenv.nix` that nixfmt would rewrite
- **THEN** the `adopt: nixfmt` check fails and the gate exits non-zero

#### Scenario: The adoption script stops creating devenv.nix
- **WHEN** a change makes `scripts/adopt.sh` create no `devenv.nix` in a fresh repository, or fail there
- **THEN** the `adopt: nixfmt` check fails rather than passing with nothing to check

### Requirement: The gate builds the module and every profile
The gate SHALL build this repository's own shell, which builds the module's packages and so runs their build-time tests, and the `ci` and `developer` shells of every fixture under `tests/fixtures`, each with the module's `devenv.lock`, all with the memory variables unset. It SHALL also build its own shell with a placeholder memory store and with auto memory off, together and each alone, so every combination is evaluated.

Tested by: the gate itself.

#### Scenario: A guard test fails
- **WHEN** a change makes a case in `claude-guard-test.py` fail
- **THEN** the shell build fails and the gate exits non-zero

#### Scenario: A profile breaks
- **WHEN** a change makes a fixture's `ci` shell fail to evaluate or build
- **THEN** the gate fails for that fixture and profile

#### Scenario: The configured build
- **WHEN** the gate runs
- **THEN** one build of this repository's shell has `COLDLOGIC_MEMORY_URL` set to a placeholder host it never contacts, `COLDLOGIC_MEMORY_USER` set and `COLDLOGIC_DISABLE_AUTO_MEMORY=1`

#### Scenario: The mixed builds
- **WHEN** the gate runs
- **THEN** one build has only `COLDLOGIC_MEMORY_URL` and `COLDLOGIC_MEMORY_USER` set (`build: shell (memory store, auto memory on)`), and one only `COLDLOGIC_DISABLE_AUTO_MEMORY=1` (`build: shell (auto memory off)`)

#### Scenario: The memory settings break
- **WHEN** a change makes the settings generated with the memory store configured, or with only one of the store and the switch, fail to evaluate, and the shell without either still builds
- **THEN** the build for that combination fails and the gate exits non-zero

#### Scenario: The developer's own variable
- **WHEN** the gate runs on a machine, or in a session, where `COLDLOGIC_MEMORY_URL` or `COLDLOGIC_DISABLE_AUTO_MEMORY` is set
- **THEN** its ordinary shell and fixture builds still evaluate with neither, and its configured build uses the placeholder

### Requirement: The gate runs the same from a session, a terminal and CI
The gate SHALL take its tools from the nixpkgs revision `devenv.lock` pins rather than from `PATH`, and SHALL NOT need to write the shell's generated files, so it gives the same result inside a sandboxed Claude Code session, in a terminal and in CI.

Tested by: the session run in the change's tasks.

#### Scenario: Fresh worktree in a session
- **WHEN** a session runs `devenv shell --quiet -- scripts/check.sh` in a new worktree where the shell's git-hooks install and file tasks fail
- **THEN** the gate's checks run and its result reflects only the checks

#### Scenario: No tools on PATH
- **WHEN** the gate runs with only `nix`, `devenv`, `git` and a POSIX userland on `PATH`
- **THEN** every check runs

### Requirement: Pull requests and main run the gate
A workflow SHALL run the gate on every pull request and every push to main, as a job named `check` on Linux, with the repository token limited to `contents: read` and no secrets.

Tested by: the workflow's run on this change's PR.

#### Scenario: PR with a failing check
- **WHEN** a PR's head fails the gate
- **THEN** the PR shows the `check` job failed

### Requirement: The gate checks each fixture's ci shell has openspec
For every fixture under `tests/fixtures`, the gate SHALL enter the fixture's `ci` shell, with the module's `devenv.lock`, and run `openspec --version` from that shell's own packages, so that an `openspec` already on the gate's `PATH` cannot pass the check.

Tested by: the gate itself, and the deliberate-failure run in the change's tasks.

#### Scenario: openspec leaves the ci profile
- **WHEN** a change removes `openspec` from what the module adds to `ci`
- **THEN** the `ci openspec` check fails for each fixture and the gate exits non-zero

#### Scenario: openspec only on the gate's own PATH
- **WHEN** the gate runs from the developer shell, whose `PATH` has `openspec`, and a fixture's `ci` shell has none of its own
- **THEN** the `ci openspec` check for that fixture still fails

#### Scenario: openspec is there
- **WHEN** every fixture's `ci` shell has `openspec`
- **THEN** each `ci openspec` check prints the version and passes

### Requirement: The gate fails a settings link target directly in the store
The gate's shell and fixture `developer` builds SHALL fail when the Claude Code settings link, in symlink mode, would target anything but the module's own file, and when that file is itself a link or differs from the generated settings. The check SHALL be of the evaluated target and the built directory, not of a link on disk, since a session's checkout may have no settings link.

Tested by: the deliberate-failure runs in the change's tasks.

#### Scenario: The override is lost
- **WHEN** a change makes the settings link target the generator's output, a file directly in the store
- **THEN** the shell's evaluation fails with a message naming the settings path and #157, and the gate exits non-zero

#### Scenario: The directory holds a link
- **WHEN** a change makes the directory's `settings.json` a symlink to a file directly in the store
- **THEN** the directory's build fails, so the shell build fails and the gate exits non-zero

#### Scenario: A fresh worktree in a session
- **WHEN** the gate runs in a worktree that has no `.claude/settings.json`
- **THEN** both checks still run, as they read no file in the checkout

### Requirement: The gate checks the layout the pinned openspec writes
The gate SHALL run the pinned `openspec`'s `openspec init`, as the shell runs it, in a Nix build, and fail when what it writes isn't the layout the module expects or the prune would not recognise it. No package or shell the module provides SHALL depend on that build, so a project on another `openspec` still builds its shell.

Tested by: the gate itself (step `openspec layout`), and the deliberate-failure run in the change's tasks.

#### Scenario: An upgrade changes the layout
- **WHEN** an update of the pinned nixpkgs brings an `openspec` that writes another layout
- **THEN** the `openspec layout` check fails and the gate exits non-zero

#### Scenario: A project on another openspec
- **WHEN** a project's own nixpkgs has an `openspec` that writes another layout
- **THEN** `devenv build shell` still succeeds there
