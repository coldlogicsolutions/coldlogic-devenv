# Spec Delta

## MODIFIED Requirements

### Requirement: Only regenerable or generated ignored files may be lost
Ignored paths that SHALL NOT keep a worktree: at its top, `target`, `node_modules`, `.devenv.flake.nix`, `.mcp.json`, `.pre-commit-config.yaml`, `.claude/settings.json`, Nix's and OpenSpec's output (the next four requirements); at any depth, `.devenv`, `.direnv`, `__pycache__`, `.DS_Store`, and `devenv.lock` or `.devenv.flake.nix` beside a `devenv.nix`. Any other ignored file SHALL keep it, logged by name.

Tested by: `packages/prune-worktrees-test.sh`.

#### Scenario: Only regenerable or generated ignored files
- **WHEN** a merged, idle worktree's only ignored files are devenv's caches and bookkeeping in `.devenv/`, `node_modules/` and `target/` at its top, and `.claude/settings.json`, `.mcp.json`, `result` and `result-dev` links into `/nix/store/`, and OpenSpec's generated skill directories, skill links and command files
- **THEN** it is removed

#### Scenario: An ignored secrets file
- **WHEN** a merged, idle worktree has an ignored `.env`, `.dev.vars` or `devenv.local.nix`
- **THEN** it is left in place with the file, and the log names the file

#### Scenario: A nested build directory
- **WHEN** a merged, idle worktree has an ignored `sub/node_modules`, `sub/target` or `sub/result`
- **THEN** it is left in place

#### Scenario: A file inside a top-level pattern's directory
- **WHEN** a merged, idle worktree has an ignored `result-data/.dev.vars`, `.claude/skills/openspec-x/.dev.vars` or `.agents/skills/openspec-x/.dev.vars`, and none of those directories is ignored as a whole
- **THEN** it is left in place, and the log names the file

#### Scenario: An unknown devenv-like name
- **WHEN** a merged, idle worktree has an ignored `.devenv.other`, or a `sub/.devenv.flake.nix` with no `sub/devenv.nix`
- **THEN** it is left in place, and the log names the file

### Requirement: Nix's and OpenSpec's output is known by its form
A top-level `result` or `result-*` SHALL count as regenerable only as a link into `/nix/store/`; `.claude/skills/openspec*` only as a skill directory or a skill link (defined below), and `.claude/commands/opsx` only as a directory holding just `*.md` files, as `openspec init` writes or wrote them. Anything else by those names SHALL keep the worktree, logged by name.

Tested by: `packages/prune-worktrees-test.sh`.

#### Scenario: Not Nix's or OpenSpec's output
- **WHEN** a merged, idle worktree has a `result-2026-q3/` directory, a `result` file, a `result` link outside `/nix/store/`, a `.claude/commands/opsx` link, or a `.claude/skills/openspec-*` or `.claude/commands/opsx` directory holding another file
- **THEN** it is left in place, and the log names the path

## ADDED Requirements

### Requirement: OpenSpec's skill directories are known by their form
A skill directory SHALL be a real directory holding nothing but a regular `SKILL.md` and a real `references` directory of regular `*.md` files; either may be missing, as after a failed `openspec init`. `.agents/skills/openspec*` and a real directory at `.claude/skills/openspec*` SHALL count as regenerable only as a skill directory. A link or anything else in one SHALL keep the worktree, logged by name.

Tested by: `packages/prune-worktrees-test.sh`.

#### Scenario: The generated layout
- **WHEN** a merged, idle worktree's ignored files are `.agents/skills/openspec/SKILL.md`, `.agents/skills/openspec/references/answers.md`, `.agents/skills/openspec-explore/SKILL.md`, `.agents/skills/.openspec-target` and the two skill links, with the project ignoring `/.agents/skills/openspec*` and `/.agents/skills/.openspec-target`
- **THEN** it is removed

#### Scenario: What a failed sandboxed init leaves
- **WHEN** a merged, idle worktree's ignored files are only `.agents/skills/openspec-explore/SKILL.md`, or only an empty `.agents/skills/openspec-explore/`, or only `.agents/skills/.openspec-target`, with no link in `.claude/skills`
- **THEN** it is removed

#### Scenario: Another file in a skill directory
- **WHEN** a merged, idle worktree has `.agents/skills/openspec-explore/notes.txt`, `.agents/skills/openspec-explore/data/x.md` or `.agents/skills/openspec/references/secrets.env`
- **THEN** it is left in place, and the log names the path

#### Scenario: A link in a skill directory
- **WHEN** `.agents/skills/openspec-explore`, its `SKILL.md` or a file in its `references` is a symbolic link
- **THEN** the worktree is left in place, and the log names the path

### Requirement: The shared skills directory is regenerable only when it holds nothing else
`.agents/skills/.openspec-target` SHALL count as regenerable only as a regular file, `.agents/skills` only as a real directory holding just that file and skill directories named `openspec*`, and `.agents` only as a real directory holding just such a `skills`. A link or anything else there SHALL keep the worktree, logged by name.

Tested by: `packages/prune-worktrees-test.sh`.

#### Scenario: All of .agents ignored
- **WHEN** the project ignores `/.agents/` as a whole and a merged, idle worktree's `.agents` holds only the generated layout, or only what a failed init left
- **THEN** it is removed

#### Scenario: Other content in .agents
- **WHEN** the project ignores `/.agents/` as a whole and a merged, idle worktree has `.agents/skills/mine/SKILL.md` or `.agents/notes.md` beside the generated skills
- **THEN** it is left in place, and the log names that path

#### Scenario: A link in place of a directory or the marker
- **WHEN** `.agents`, `.agents/skills` or `.agents/skills/.openspec-target` is a symbolic link
- **THEN** the worktree is left in place, and the log names the path

### Requirement: A skill link counts only when it points at its own skill
A symbolic link at `.claude/skills/<name>`, with `<name>` starting `openspec`, SHALL count as regenerable only when its target reads exactly `../../.agents/skills/<name>`, whether or not that target exists. The command SHALL compare the link's text and SHALL NOT follow it. A link with any other target SHALL keep the worktree, logged by name.

Tested by: `packages/prune-worktrees-test.sh`.

#### Scenario: A dangling skill link
- **WHEN** a merged, idle worktree's only ignored file is `.claude/skills/openspec-explore`, a link to `../../.agents/skills/openspec-explore`, and `.agents` doesn't exist
- **THEN** it is removed

#### Scenario: A link somewhere else
- **WHEN** `.claude/skills/openspec-explore` links to an absolute path, to `../../.agents/skills/openspec-propose`, or to `../../.agents/skills/openspec-explore/../../../data`
- **THEN** the worktree is left in place, and the log names the link
