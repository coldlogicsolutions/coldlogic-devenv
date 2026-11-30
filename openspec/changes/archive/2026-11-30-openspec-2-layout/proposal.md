# Proposal

## Why

The module's `openspec` is now 2.2.0, and `coldlogic:openspec-files`, `scripts/adopt.sh` and `coldlogic-prune-worktrees` still expect the pre-2.0 layout (#144). OpenSpec 2 writes no `.claude/commands/opsx/`, keeps the skills as real directories in `.agents/skills/` with relative links from `.claude/skills/`, adds a skill named `openspec` (no hyphen), and by default installs the skills machine-wide in the user's home. The effects today:

- Once the links exist, the task's opt-in check (`git check-ignore .claude/skills/openspec-explore/SKILL.md`) exits 128, "beyond a symbolic link", so the task exits silently on every shell and never regenerates after an upgrade.
- Where the check still passes, "present" requires an `opsx` command, so it is never set and `openspec init` reruns on every shell, failing inside a session with the "couldn't generate" notice although the skills are there.
- A plain `openspec init --tools claude` in a fresh project writes to `~/.agents/skills` and `~/.claude/skills`, outside the project.
- Adopted projects don't ignore `.agents/`, so the generated skills show as untracked files, and their directory-only line `/.claude/skills/openspec-*/` doesn't ignore a link.
- `coldlogic-prune-worktrees` recognises neither `.agents/` nor the links, so a worktree holding generated skills is never pruned.

## What Changes

- `coldlogic:openspec-files` generates at project scope only (`openspec init --tools claude --scope project`), with OpenSpec's per-user config, data and state directories pointed at a throwaway directory, so nothing is written to the user's home. A configuration of the module's own there names the twelve workflows, so every checkout gets the same skills. In a project whose `openspec/specs` or `openspec/changes/archive` is empty or missing, it leaves OpenSpec's `.gitkeep` there, untracked.
- The opt-in check tests paths that work with the links in place (the link paths themselves and the `.agents/skills` paths), and no longer mentions `opsx`. A tracked OpenSpec skill still means "not opted in".
- "Present" means at least one `.claude/skills/openspec*/SKILL.md` is readable, which covers the `openspec` skill and needs no command file.
- A project whose `.gitignore` has only the older lines gets no generation and a one-line notice naming `scripts/adopt.sh`, until the new lines are there. The task never edits `.gitignore`.
- The task's logic moves from an inline string in `devenv.nix` to `packages/openspec-files.sh`, tested at build time with a stub `openspec`, plus a step of the gate that runs the real `openspec init` in the build sandbox to pin the layout against the next upgrade.
- `scripts/adopt.sh` ignores `/.claude/skills/openspec*`, `/.agents/skills/openspec*` and `/.agents/skills/.openspec-target`, as narrow as the layout allows so a project's other `.agents` content stays visible to git, and untracks committed copies at those paths.
- `coldlogic-prune-worktrees` treats the generated `.agents` content and the links as disposable, under a strict check of their form, including the partial layouts a failed sandboxed `openspec init` leaves. Anything else keeps the worktree.
- README and the three specs say "skills" where they said "skills and commands", and name the new paths.

Not in this change: #60 (default `openspec init --tools none`), and the plugin conventions' `/opsx:*` names, which go to claude-plugins-coldlogic as a hand-off issue. Harness worktrees still generate nothing, by design.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `openspec-files`: the opt-in check, the presence rule and the generation command change; generation is confined to the project; a project with out-of-date ignore lines is told.
- `project-adoption`: the ignore lines and the untracked paths for OpenSpec's generated skills change.
- `session-notices`: the session-only files are named without OpenSpec's commands.
- `gate`: a step checks the layout the pinned `openspec` writes.
- `worktree-cleanup`: OpenSpec 2's generated `.agents` content and skill links count as regenerable, by their form.

## Impact

- `devenv.nix`: the `coldlogic:openspec-files` task and its comment; a new package import.
- New `packages/openspec-files.sh`, `packages/openspec-files.nix`, `packages/openspec-files-test.sh`, `packages/openspec-files-layout-test.sh`, and `scripts/openspec-layout-test.nix`, a step of `scripts/check.sh`.
- `scripts/adopt.sh`, `scripts/adopt-test.nix`.
- `packages/prune-worktrees.sh`, `packages/prune-worktrees-test.sh`.
- `README.md` (adoption step 3, the "What's here" rows for `devenv.nix` and `scripts/check.sh`).
- Adopted projects: each needs one run of `scripts/adopt.sh` and a commit of its `.gitignore` before the shell generates skills again. Until then they get the notice, and whatever skills they have stay as they are.
- The gate now also builds a derivation that runs `openspec init` in the Nix sandbox. A build of the shell doesn't.
