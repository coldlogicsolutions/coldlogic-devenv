# project-adoption Specification

## Purpose
`scripts/adopt.sh` moves an existing project onto the module, or sets up a new one with it. It changes only the working tree and the index (untracking generated files), never commits, and lists what it couldn't do for the developer.

## Requirements

### Requirement: Adoption starts from a clean tree in the project's repository
The script SHALL refuse to run outside a git repository, and SHALL refuse a working tree with uncommitted changes unless `--allow-dirty` is passed.

Tested by: none.

#### Scenario: Uncommitted changes
- **WHEN** a developer runs `scripts/adopt.sh` with modified files
- **THEN** it exits non-zero and suggests committing, stashing or `--allow-dirty`

### Requirement: The profile is chosen from the project
Unless `--profile rust-lib|rust-worker|none` is given, the script SHALL choose `rust-worker` for a Cargo project with a wrangler config, `rust-lib` for any other Cargo project, and `none` otherwise.

Tested by: none.

#### Scenario: Cargo project with wrangler
- **WHEN** the project has `Cargo.toml` and a wrangler config and no `--profile`
- **THEN** `devenv.yaml` imports `coldlogic-devenv/profiles/rust-worker`

### Requirement: The project is wired to the module
The script SHALL add the `nixpkgs`, `git-hooks`, `rust-overlay` and `coldlogic-devenv` inputs, the imports and `profile: developer` to `devenv.yaml`, leaving existing inputs alone. It SHALL create an empty `devenv.nix` if missing. It SHALL copy the update workflow and add a direnv `.envrc` unless `--no-workflow` or `--no-envrc` is passed.

Tested by: none.

#### Scenario: Existing nixpkgs input
- **WHEN** the project's `devenv.yaml` already declares `nixpkgs`
- **THEN** the script leaves that declaration as it was

### Requirement: New inputs are locked when needed
Unless `--no-update` is passed, the script SHALL run `devenv update` when `devenv.lock` is missing or lacks a declared input, and SHALL otherwise leave the lock alone. When devenv isn't installed it SHALL list locking among the remaining steps.

Tested by: none.

#### Scenario: Lock already covers every input
- **WHEN** the project's `devenv.lock` locks every input `devenv.yaml` declares and the script adds none
- **THEN** the script doesn't run `devenv update`

### Requirement: Generated files are ignored and untracked
The script SHALL add the generated files (`.devenv*`, `devenv.local.*`, `.claude/settings.json`, `.claude/worktrees/`, `.mcp.json`, `.pre-commit-config.yaml`, OpenSpec's generated skills) to `.gitignore`. It SHALL untrack a committed `.claude/settings.json`, `.mcp.json` or `.pre-commit-config.yaml`, moving it to `.devenv/adopt-backup/` so it can be ported.

Tested by: `scripts/adopt-test.nix` for OpenSpec's lines; none for the rest.

#### Scenario: Tracked settings
- **WHEN** the project tracks `.claude/settings.json`
- **THEN** the script untracks it, keeps a copy in `.devenv/adopt-backup/`, and lists porting its rules among the remaining steps

### Requirement: Committed OpenSpec skills are untracked where the shell regenerates them
In a project with `openspec/config.yaml`, the script SHALL untrack committed OpenSpec skills and commands (`.claude/skills/openspec*`, `.agents/skills/openspec*`, `.agents/skills/.openspec-target`, `.claude/commands/opsx`), leaving the working copies for the shell to regenerate. Elsewhere it SHALL leave them tracked.

Tested by: `scripts/adopt-test.nix` for "Committed OpenSpec 2 skills"; none for the rest.

#### Scenario: Project without OpenSpec
- **WHEN** the project tracks `.claude/commands/opsx/explore.md` and has no `openspec/config.yaml`
- **THEN** the script leaves the file tracked

#### Scenario: Committed OpenSpec 2 skills
- **WHEN** a project with `openspec/config.yaml` tracks `.agents/skills/openspec-explore/SKILL.md` and the link `.claude/skills/openspec-explore`
- **THEN** the script untracks both and leaves both in the working tree

### Requirement: Adoption is idempotent
Running the script again on an adopted project whose adoption is committed SHALL change nothing.

Tested by: none.

#### Scenario: Second run
- **WHEN** a developer commits the first run's changes and runs `scripts/adopt.sh --no-update` again
- **THEN** `git status` shows no new changes

### Requirement: A missing gate is listed for the developer
When the project has no `scripts/check.sh`, the script SHALL list adding one among the steps left for the developer, saying it must run the project's checks and exit non-zero on any failure. It SHALL NOT create the file, and SHALL say nothing about it when the file exists.

Tested by: none.

#### Scenario: Project without a gate
- **WHEN** a developer runs `scripts/adopt.sh` in a project with no `scripts/check.sh`
- **THEN** "Needs you" lists adding `scripts/check.sh`, and the script creates no such file

#### Scenario: Project with a gate
- **WHEN** the project has `scripts/check.sh`
- **THEN** the script's output doesn't mention it

### Requirement: Nix files the script creates are already formatted
Every `.nix` file the script creates SHALL pass `nixfmt --check` with the nixfmt the module's `devenv.lock` pins, so the nixfmt hook doesn't stop the project's first commit. The project's hook uses its own nixpkgs' nixfmt, which can differ.

Tested by: `scripts/adopt-test.nix` (gate step `adopt: nixfmt`), "New project" only. "Existing devenv.nix": none.

#### Scenario: New project
- **WHEN** a developer runs `scripts/adopt.sh --no-update` in a git repository with no `devenv.nix`
- **THEN** `nixfmt --check` passes on the `devenv.nix` the script created

#### Scenario: Existing devenv.nix
- **WHEN** the project already has a `devenv.nix`
- **THEN** the script leaves the file's formatting as it was

### Requirement: OpenSpec's ignore lines cover its layout and nothing else
The lines the script adds for OpenSpec SHALL be `/.claude/skills/openspec*`, `/.claude/commands/opsx/`, `/.agents/skills/openspec*` and `/.agents/skills/.openspec-target`. With them, git SHALL ignore each generated skill directory, each skill link and the `openspec` skill, and SHALL NOT ignore anything else under `.agents/`. A project adopted with older lines SHALL get the missing ones on its next run, with its existing lines left as they are.

Tested by: `scripts/adopt-test.nix`.

#### Scenario: The generated layout is ignored
- **WHEN** a developer runs the script in a fresh repository, then creates `.agents/skills/openspec/SKILL.md`, `.agents/skills/openspec-explore/SKILL.md`, `.agents/skills/.openspec-target` and the links `.claude/skills/openspec` and `.claude/skills/openspec-explore`
- **THEN** `git check-ignore` reports every one of those five paths as ignored

#### Scenario: The project's own .agents content
- **WHEN** the adopted project then creates `.agents/skills/mine/SKILL.md` and `.agents/notes.md`
- **THEN** `git check-ignore` reports neither as ignored

#### Scenario: Adopted before OpenSpec 2
- **WHEN** a project's `.gitignore` already has every line an earlier version of the script added, with `/.claude/skills/openspec-*/` among them
- **THEN** the script appends only the lines that are missing, keeps the old ones, and a second run changes nothing
