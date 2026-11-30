# Spec Delta

## MODIFIED Requirements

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

## ADDED Requirements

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
