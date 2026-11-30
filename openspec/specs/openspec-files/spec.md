# openspec-files Specification

## Purpose
Every developer shell provides `openspec`, and generates OpenSpec's Claude Code skills from it rather than tracking them, because a session's sandbox can't write `.claude/skills` and tracked copies broke git (#32).

## Requirements

### Requirement: The developer shell provides openspec
The developer profile SHALL put the module's `openspec` on the PATH and allow `openspec *` without a prompt.

Tested by: none.

#### Scenario: Validating specs in a session
- **WHEN** a session runs `openspec validate --strict`
- **THEN** it runs the module's `openspec` with no permission prompt

### Requirement: Skills are generated only where the project opts in
The shell SHALL generate OpenSpec's Claude Code skills only when `openspec/config.yaml` exists, git ignores every path of OpenSpec's layout and git tracks none of OpenSpec's skill files ("The opt-in check reads the layout's own paths"). Otherwise it SHALL change nothing, so a project that still tracks them keeps its tree unchanged. It SHALL leave other tools' files to the project.

Tested by: `packages/openspec-files-test.sh`.

#### Scenario: No OpenSpec in the project
- **WHEN** a project has no `openspec/config.yaml`
- **THEN** the shell generates nothing

#### Scenario: Project still tracks the skills
- **WHEN** `.agents/skills/openspec-explore/SKILL.md` or `.claude/skills/openspec-explore` is tracked, whatever `.gitignore` says
- **THEN** the shell doesn't run `openspec init` and leaves `.claude/` and `.agents/` untouched

### Requirement: Generation runs only when openspec changes or files are missing
The shell SHALL run `openspec init --tools claude --scope project` non-interactively and with telemetry off, and record the `openspec` store path and the module's configuration in `$DEVENV_STATE/coldlogic-openspec` once a run has succeeded and a `.claude/skills/openspec*/SKILL.md` can be read. It SHALL skip generation while that stamp matches and such a file can be read.

Tested by: `packages/openspec-files-test.sh`, `packages/openspec-files-layout-test.sh`.

#### Scenario: Unchanged openspec
- **WHEN** the stamp matches the module's `openspec` and the skills are present
- **THEN** the shell doesn't run `openspec init`

#### Scenario: openspec upgraded
- **WHEN** a module update changes the `openspec` store path
- **THEN** the next shell regenerates the skills

#### Scenario: The module's configuration changed
- **WHEN** the stamp's store path matches and its configuration doesn't, or the stamp holds the store path alone, as an earlier module wrote it
- **THEN** the next shell regenerates the skills

#### Scenario: Links left dangling
- **WHEN** the stamp matches and every `.claude/skills/openspec*` is a link whose target is gone
- **THEN** the next shell regenerates the skills

#### Scenario: A run that wrote nothing here
- **WHEN** `openspec init` exits 0 and no `.claude/skills/openspec*/SKILL.md` can be read afterwards
- **THEN** the stamp isn't written, and the shell warns that the skills couldn't be generated

### Requirement: Generation never fails the shell
When `openspec init` fails, as it does inside a sandboxed session, the shell SHALL warn and continue. The warning SHALL say the skills may be out of date if a skill exists, or otherwise that they couldn't be generated, and tell the developer to enter the shell from a terminal. Inside a session the warning SHALL follow the session-notices once-per-session rule.

Tested by: `packages/openspec-files-test.sh`, `packages/session-shell-test.sh`.

#### Scenario: First shell inside a session
- **WHEN** a session enters the shell in the checkout it started in, in a project with OpenSpec and no generated skills
- **THEN** stderr shows `coldlogic: couldn't generate OpenSpec's Claude Code skills; enter the shell from a terminal, outside a Claude Code session`, and the shell starts

#### Scenario: Later shells in that session
- **WHEN** the same session enters the shell there again and generation fails the same way
- **THEN** the shell prints nothing about the skills, and starts

#### Scenario: A terminal shell
- **WHEN** generation fails in a shell entered from a terminal
- **THEN** the warning is printed on that shell and on every later one that fails

#### Scenario: A failed run left skill directories
- **WHEN** `openspec init` writes `.agents/skills/openspec-explore/SKILL.md`, then fails creating `.claude/skills`
- **THEN** the warning says the skills couldn't be generated, the directory is left as it is, and the shell starts

### Requirement: A session generates skills only where it reads them
Inside a session that reads its Claude Code files from another checkout (session-notices), the shell SHALL NOT run `openspec init` and SHALL print nothing about the skills: that session's skills come from the checkout it started in. Where the session's own checkout is this one, or can't be told, and outside a session, generation SHALL run as before.

Tested by: `packages/openspec-files-test.sh`, `packages/session-shell-test.sh`.

#### Scenario: A worktree the session entered
- **WHEN** a session started in the main checkout enters the shell in an EnterWorktree worktree or a subagent's worktree that has no generated skills
- **THEN** the shell doesn't run `openspec init`, creates nothing under `.claude/` or `.agents/`, and prints nothing about the skills

#### Scenario: The checkout the session started in
- **WHEN** a session enters the shell in the checkout it started in and the stamp doesn't match
- **THEN** the shell runs `openspec init` as before

#### Scenario: A terminal shell in a worktree
- **WHEN** a developer enters the shell from a terminal in a worktree
- **THEN** the skills are generated there as before

### Requirement: The opt-in check reads the layout's own paths
The paths git must ignore SHALL be `.claude/skills/openspec`, `.claude/skills/openspec-explore`, `.agents/skills/openspec`, `.agents/skills/openspec-explore` and `.agents/skills/.openspec-target`. The paths git must not track SHALL be `.claude/skills/openspec*`, `.agents/skills/openspec*` and `.agents/skills/.openspec-target`. The check SHALL give the same answer whether or not the skill links exist.

Tested by: `packages/openspec-files-test.sh`.

#### Scenario: The links already exist
- **WHEN** the project ignores all five paths, `.claude/skills/openspec-explore` is a link into `.agents/skills/`, and the stamp doesn't match the module's `openspec`
- **THEN** the shell regenerates the skills

#### Scenario: git can't say what it tracks
- **WHEN** `git ls-files` fails
- **THEN** the shell doesn't run `openspec init` and prints nothing about the skills, whatever the project ignores

#### Scenario: All of .agents ignored
- **WHEN** the project ignores `/.agents/` as a whole and `/.claude/skills/openspec*`
- **THEN** the shell generates the skills

#### Scenario: One line missing
- **WHEN** the project ignores `/.claude/skills/openspec*` and nothing under `.agents`
- **THEN** the shell doesn't run `openspec init`

### Requirement: Generation writes only inside the project
Generation SHALL always pass `--scope project`, whatever `OPENSPEC_SKILLS_SCOPE` or the user's OpenSpec configuration says. It SHALL write nothing under the user's home, and SHALL NOT modify `openspec/config.yaml` or any other tracked file.

Tested by: `packages/openspec-files-test.sh` for the arguments; `packages/openspec-files-layout-test.sh` for the home and the tracked files, with the module's `openspec`.

#### Scenario: A fresh project
- **WHEN** generation runs in an opted-in project that has no skills, no `openspec/specs` and no `openspec/changes/archive`, with `HOME` set to an empty directory
- **THEN** the skills are real directories under `.agents/skills/`, each linked from `.claude/skills/<name>` as `../../.agents/skills/<name>`, and `HOME` is still empty

#### Scenario: The user chose global scope
- **WHEN** the environment has `OPENSPEC_SKILLS_SCOPE=global`
- **THEN** `openspec init` is still run with `--scope project`

### Requirement: OpenSpec's per-user directories are redirected
Generation SHALL point OpenSpec's per-user configuration, data and state directories at a temporary directory it removes afterwards, so the list of projects OpenSpec keeps is not written to the user's home. When it can't create that directory it SHALL NOT run `openspec init`, and SHALL warn as for a failed run.

Tested by: `packages/openspec-files-test.sh`.

#### Scenario: A run
- **WHEN** generation runs `openspec init`
- **THEN** `XDG_CONFIG_HOME`, `XDG_DATA_HOME` and `XDG_STATE_HOME` name directories under one temporary directory outside `HOME` and the project, and that directory is gone when the shell starts

#### Scenario: No temporary directory
- **WHEN** the temporary directory can't be created
- **THEN** `openspec init` isn't run, and the shell warns that the skills couldn't be generated

### Requirement: Only OpenSpec's .gitkeep files show in git
The only new files generation leaves that git shows SHALL be OpenSpec's empty `openspec/specs/.gitkeep` and `openspec/changes/archive/.gitkeep`, each only where its directory was empty or missing.

Tested by: `packages/openspec-files-layout-test.sh`, with the module's `openspec`.

#### Scenario: Neither directory exists
- **WHEN** generation runs in an opted-in project with no `openspec/specs` and no `openspec/changes/archive`
- **THEN** `git status` shows the two untracked `.gitkeep` files and nothing else

#### Scenario: One directory has content
- **WHEN** generation runs in an opted-in project with a file in `openspec/specs` and an empty `openspec/changes/archive`
- **THEN** `git status` shows `openspec/changes/archive/.gitkeep` and nothing else

#### Scenario: Both directories have content
- **WHEN** generation runs in an opted-in project with a file in each of the two
- **THEN** `git status` shows no change

### Requirement: Every checkout gets the same skills
Generation SHALL give `openspec init` the module's own OpenSpec configuration, in place of the user's: profile `custom`, delivery `skills`, and the workflows `propose`, `explore`, `new`, `continue`, `apply`, `update`, `ff`, `sync`, `archive`, `bulk-archive`, `verify` and `onboard`. When it can't write that file it SHALL NOT run `openspec init`, and SHALL warn as for a failed run.

Tested by: `packages/openspec-files-test.sh`; `packages/openspec-files-layout-test.sh` for the skills it produces.

#### Scenario: The user's own profile
- **WHEN** the user's OpenSpec configuration names other workflows, or there is none
- **THEN** the checkout has a skill for each of the twelve workflows, and the `openspec` skill

#### Scenario: The configuration can't be written
- **WHEN** the temporary directory's configuration file can't be written
- **THEN** `openspec init` isn't run, and the shell warns that the skills couldn't be generated

### Requirement: A project that tracks files at the layout's paths is told so
Where that line is printed ("A project with out-of-date ignore lines is told") and git tracks a file at `.claude/skills/openspec*`, `.agents/skills/openspec*` or `.agents/skills/.openspec-target`, the line SHALL instead say that git tracks files there, name one, and say that `scripts/adopt.sh` untracks them and they stay on disk. It SHALL still be one line.

Tested by: `packages/openspec-files-test.sh`.

#### Scenario: A skill of the project's own
- **WHEN** an opted-in project tracks `.agents/skills/openspec-mine/SKILL.md`
- **THEN** the shell doesn't run `openspec init`, and the one line names that file and says `scripts/adopt.sh` untracks it and leaves it on disk

#### Scenario: Nothing tracked there
- **WHEN** the project's ignore lines are out of date and git tracks no file at those paths
- **THEN** the line doesn't say anything is tracked or will be untracked

### Requirement: A project with out-of-date ignore lines is told
When `openspec/config.yaml` exists and the opt-in check fails, but git ignores `.claude/skills/openspec`, `.claude/skills/openspec-explore` or `.claude/commands/opsx/explore.md`, the shell SHALL print one line saying the skills aren't generated and naming `scripts/adopt.sh` as the fix, following the session-notices once-per-session rule. It SHALL NOT edit `.gitignore`. A project that ignores none of those three SHALL get no message.

Tested by: `packages/openspec-files-test.sh`.

#### Scenario: Adopted before OpenSpec 2
- **WHEN** a project's `.gitignore` has `/.claude/skills/openspec-*/` and `/.claude/commands/opsx/` and no `.agents` line
- **THEN** the shell doesn't run `openspec init`, stderr shows one line starting `coldlogic: OpenSpec's Claude Code skills aren't generated here` that names `scripts/adopt.sh`, `.gitignore` is unchanged, and the shell starts

#### Scenario: Never opted in, and tracking skills
- **WHEN** a project ignores none of the three paths and tracks `.claude/skills/openspec-explore/SKILL.md`
- **THEN** the shell prints nothing about the skills

#### Scenario: Never opted in
- **WHEN** a project has `openspec/config.yaml` and ignores none of the three paths
- **THEN** the shell prints nothing about the skills

#### Scenario: The lines are added
- **WHEN** the project then ignores all five paths of the opt-in check
- **THEN** the next shell generates the skills and no longer prints the line
