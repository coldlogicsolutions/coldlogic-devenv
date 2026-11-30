# Design

## Context

See proposal.md for the motivation. What shapes the approach:

**Checked, by reading the code at `origin/main` (034f1bc) and the pinned `openspec` 2.2.0 package, or by running git in a scratch repository. No `openspec init` or `openspec update` was run.**

- `devenv.nix:1241-1288` is the whole task, an inline shell string with no test. Its opt-in check is `git check-ignore -q` on `.claude/skills/openspec-explore/SKILL.md` and `.claude/commands/opsx/explore.md`; "present" needs both a `.claude/skills/openspec-*/SKILL.md` and a `.claude/commands/opsx/*.md`; the init call has no `--scope`.
- With `.claude/skills/openspec-explore` a link, `git check-ignore .claude/skills/openspec-explore/SKILL.md` exits 128 with "pathspec ... is beyond a symbolic link". The task reads any non-zero status as "not opted in" and exits silently.
- The directory-only line `/.claude/skills/openspec-*/` does not ignore `.claude/skills/openspec-explore` when that is a link, nor when it doesn't exist yet. `/.claude/skills/openspec*`, `/.agents/skills/openspec*` and `/.agents/skills/.openspec-target` ignore all five probe paths and leave `.agents/skills/mine` and `.agents/notes` visible. With `/.agents/` ignored as a whole, `git check-ignore` also reports the paths below it as ignored.
- `git status --porcelain --ignored=matching --untracked-files=all`, which the prune's clean check uses, lists under the narrow lines `.agents/skills/.openspec-target`, each `.agents/skills/openspec*/` directory (an empty one included) and each `.claude/skills/openspec*` link separately; with `/.agents/` ignored as a whole it lists `.agents/` once.
- The 2.2.0 project-scope layout, as it sits in this repository's main checkout: `.agents/skills/.openspec-target` (one line, `claude own-files`), 13 real directories `.agents/skills/openspec*`, each holding `SKILL.md`, with `openspec` also holding `references/` with three `.md` files; and 13 links `.claude/skills/<name>` whose text is `../../.agents/skills/<name>`. No `.claude/commands/`.
- Scope precedence in `dist/core/init.js` (`resolveSkillScope`): `--tools none`, then `--scope`, then the project already having its own skills, then `OPENSPEC_SKILLS_SCOPE`, then the global config's `skillsScope`, then global.
- `openspec init` at project scope still writes outside the project: it ends with `rememberProject`, which adds the project's path to `projects.json` in `$XDG_DATA_HOME/openspec/`, or `~/.local/share/openspec/` when that variable is unset (`dist/core/known-projects.js`, `global-config.js`). The global config is read from `$XDG_CONFIG_HOME/openspec/` or `~/.config/openspec/`.
- The skills ship inside the package: `installReleaseSkills` (`dist/core/skill-installer.js`) writes them to a temporary directory and installs from there with the lock file off at project scope. Its own comment says this needs no network.
- `createConfig` returns early when `openspec/config.yaml` exists. In non-interactive mode legacy files are cleaned up without a prompt (`handleLegacyCleanup`).
- `packages/prune-worktrees.sh` `regenerable()` knows `.claude/skills/openspec-*` only as a real directory holding just `SKILL.md`, and nothing under `.agents`.
- `scripts/adopt.sh:182` adds `/.claude/skills/openspec-*/` and `/.claude/commands/opsx/`, and nothing for `.agents`. `scripts/adopt-test.nix` already runs the script in a git repository with a temporary `HOME`.
- `packages/prune-worktrees-test.sh` and the other package tests run when `devenv build shell` builds the package, which the gate does.
- This repository's own `.gitignore` has `/.claude/skills/openspec*` and `/.agents/`, and its `openspec/config.yaml` has `skillsScope: project` (both from #167).

**Assumed, not checked. Unless it says otherwise, each is settled by a test this change adds, inside the build sandbox:**

- `openspec init --tools claude --scope project` works without the network, and leaves `HOME` empty once the three XDG directories are redirected.
- It leaves `openspec/config.yaml` byte-identical and adds no file `git status` shows. The second half was wrong: see D8.
- In a project still holding pre-2.0 generated files, it replaces them with the new layout. No test here settles this for unedited files; a run in the sandbox did, for 1.13.0: see Open Questions.
- `git check-ignore` on a directory path that holds tracked files answers "not ignored". The design doesn't lean on this: it asks `git ls-files` directly.

## Goals / Non-Goals

**Goals:**

- The task works with the links in place, regenerates after an upgrade, and stops rerunning on every shell.
- Nothing is written outside the project, the devenv state directory and a temporary directory.
- The task has tests, and a test fails when a later `openspec` changes the layout.
- A project's own content under `.agents` is never ignored by adopt's lines, never untracked, and never deleted by the prune.

**Non-Goals:**

- Removing skills an earlier unscoped run installed in a user's home (`~/.agents/skills`, `~/.claude/skills`). The task neither reads nor removes them.
- Generating skills in a harness worktree. A session that reads its files from another checkout still generates nothing.
- Making `openspec init` succeed inside the session sandbox. The notice stays.
- Aliasing `/opsx:*` to the `openspec-*` skill names, and #60.
- Changing this repository's own `.gitignore` to the narrow lines. Its `/.agents/` line is its own choice and the task accepts it.

## Decisions

### D1. Force project scope, and redirect OpenSpec's per-user directories

The task runs `openspec init --tools claude --scope project --no-animation` with `XDG_CONFIG_HOME`, `XDG_DATA_HOME` and `XDG_STATE_HOME` set to subdirectories of a `mktemp -d` directory that an exit trap removes. `--scope` is first in the precedence that matters here, so `OPENSPEC_SKILLS_SCOPE` and a saved global choice can't override it.

The redirect is there because `--scope project` alone does not keep the home clean: `projects.json` would land in `~/.local/share/openspec/`. Redirecting the config directory as well makes the output depend only on the pinned `openspec` and the module, which is what the stamp assumes (D7).

The redirected config directory gets a `config.json` of the module's own: profile `custom`, delivery `skills`, and the twelve workflows. Without one `openspec` uses its `core` profile, six workflows and the router, without the `verify` the process needs. The list is the `config` variable in `openspec-files.sh` and nowhere else; nothing is read from the user's file. `openspec-files-layout-test.sh` names the 13 skills it must produce. If the file can't be written, `openspec init` isn't run.

Checked in the build sandbox: run in a checkout holding all 13 skills with a configuration naming only `propose`, `openspec init` removes the others from `.agents/skills`, and their links, leaving `openspec` and `openspec-propose`. So running it with a shorter list takes skills away, in a checkout that had them; the layout test pins this.

If `mktemp` fails the task doesn't run `openspec init` at all, and warns as for a failed run. Running without the redirect would break the invariant silently.

Alternatives rejected:

- *`--scope project` only.* Leaves `projects.json` in the home, against the settled decision.
- *Set `HOME` to the temporary directory.* Also redirects everything, but `openspec` and the tools it calls read more from `HOME` than OpenSpec's own files (git's configuration, for one), and the tool reads `USERPROFILE`/`HOME` for paths this change has no reason to move.
- *`OPENSPEC_SKILLS_SCOPE=project`.* Lower precedence than "the project already has its own skills", and a variable is easier to lose than a flag the test asserts.
- *Rely on `skillsScope: project` in each project's `openspec/config.yaml`.* `init` doesn't read it for the scope decision (only `update` does), and it would need every project to commit the key.
- *Keep the redirect directory under `$DEVENV_STATE`.* The prune's `devenv_disposable` would have to learn another name, and a session's sandbox can't always write there.

### D2. The opt-in check: five probe paths, plus "nothing tracked"

Opted in means all of: `openspec/config.yaml` exists; `git check-ignore -q` succeeds for each of `.claude/skills/openspec`, `.claude/skills/openspec-explore`, `.agents/skills/openspec`, `.agents/skills/openspec-explore`, `.agents/skills/.openspec-target`; and `git ls-files` prints nothing for `.claude/skills/openspec*`, `.agents/skills/openspec*`, `.agents/skills/.openspec-target`.

Each probe is a path git can test whether the links exist or not: a link's own path is not "beyond" a link. Two names per directory (`openspec` and `openspec-explore`) catch a pattern that covers only the hyphenated names, which is exactly what `openspec-*` did. Any exit status but 0, 128 included, counts as not ignored.

The `git ls-files` test keeps the promise that a project tracking its skills never has its tree changed, without depending on how `check-ignore` treats a directory with tracked files inside.

Alternatives rejected:

- *The issue's "narrowest fix": keep the `SKILL.md` probe, drop `opsx`.* It is the probe that exits 128.
- *`git check-ignore --no-index`.* Answers from the patterns alone, so a tracked skill would read as opted in.
- *Probe the names actually present on disk.* Nothing is present before the first run, and the check must not depend on what a failed run left.
- *Read `.gitignore` for the exact lines.* Misses `.git/info/exclude`, a global excludes file and broader lines such as this repository's `/.agents/`.

### D3. Tell a project with out-of-date lines, and only that project

When the opt-in check fails, the task prints one line, under the notice key `openspec-ignore`, if git ignores `.claude/skills/openspec`, `.claude/skills/openspec-explore` or `.claude/commands/opsx/explore.md`. Those three are the signs that the project did opt in on the `.claude` side: the last is the pre-2.0 line every adopted project has, and it can still be tested because nothing replaces `.claude/commands/opsx` with a link. Otherwise the task stays silent, as today, so a project that tracks its skills on purpose, or that ignores `.agents` for its own reasons, isn't nagged on every shell.

The line: `coldlogic: OpenSpec's Claude Code skills aren't generated here: git must ignore /.claude/skills/openspec*, /.agents/skills/openspec* and /.agents/skills/.openspec-target, and track none of them; run coldlogic-devenv's scripts/adopt.sh to fix that`.

When `git ls-files` fails the task stops there, generating and saying nothing: that git couldn't answer isn't a sign that anything is tracked.

When git tracks a file at the layout's paths, whatever else is wrong, the line is a different one, under the same key: that git tracks files there, the first of them, that `adopt.sh` untracks them and they stay on disk, and that a skill of the project's own should be renamed first. The line above would send a project with its own `openspec*` skill to a script that untracks it without having said so.

It goes through the session-notices helper, so a session sees it once and a terminal on every shell. The key is separate from `openspec-files` so that one record doesn't overwrite the other. The task clears `openspec-ignore` once the check passes or the project shows no sign of opting in, and never writes `.gitignore`.

Alternatives rejected:

- *Generate anyway and let the files show as untracked.* A developer would commit them, and a tracked `.claude/skills` is what broke git inside the sandbox (#32).
- *Append the lines to `.gitignore` from the shell.* A shell entry must not dirty a tracked file; `adopt.sh` is where a project's files are changed, on request.
- *Stay silent.* It is today's failure: nothing generates and nothing says why.

### D4. Ignore lines as narrow as the layout allows

`adopt.sh` adds `/.claude/skills/openspec*`, `/.agents/skills/openspec*` and `/.agents/skills/.openspec-target`, and keeps `/.claude/commands/opsx/`.

- `.agents` is a directory other tools share: a project may track `.agents/skills/<its own skill>` or other files there. Ignoring `/.agents/` would hide new files in it from `git status`, and would make the prune's question "is all of `.agents` disposable" come up in every adopted project. The three lines name only what `openspec init` writes.
- `openspec*`, not `openspec-*`, because of the skill named `openspec`. The cost is that a project's own skill whose name starts with `openspec` is ignored when new; names with that prefix are treated as OpenSpec's, as `openspec-*` already was.
- No trailing slash: a directory-only pattern doesn't match the links.
- `/.claude/commands/opsx/` stays so that pre-2.0 files in a checkout that hasn't regenerated yet don't show as untracked.
- The old `/.claude/skills/openspec-*/` line in an adopted project is left alone: the script only appends, and the old line is harmless beside the new one.

The untrack step uses the same three paths plus `.claude/commands/opsx`, only in a project with `openspec/config.yaml`, as before.

Alternatives rejected:

- *`/.agents/`*, as the issue proposed and as this repository has. Too broad for projects with other `.agents` content.
- *Five exact lines (`openspec` and `openspec-*` for each directory).* Slightly narrower, but two more lines per project to keep in step with the task's probes, for names nobody uses.
- *Rewrite the old line in place.* The script has never edited existing lines, and idempotence is simpler to keep when it only appends.

### D5. The task's logic moves into a tested script

`packages/openspec-files.sh`, built as `coldlogic-openspec-files` by `packages/openspec-files.nix` with `writeShellApplication`, following `session-shell.nix`. `devenv.nix` runs `coldlogic-openspec-files <openspec store path> || true`; the store path is the stamp's value. The script finds `openspec`, `git` and `coldlogic-session-shell` on `PATH`, which the package's `runtimeInputs` provide and which the tests replace.

Two tests. The stub test is referenced from the package, so `devenv build shell` runs it. The layout test is a step of the gate (`scripts/openspec-layout-test.nix`, built by `check.sh` as `openspec layout`) and nothing the module provides references it: a project builds the package against its own nixpkgs, and an `openspec` there that writes another layout would fail its shell build, against "generation never fails the shell". The gate's `openspec` is the pinned one, which is where an upgrade has to be noticed.

- `openspec-files-test.sh` runs the raw script against a stub `openspec` that records its arguments and environment and writes, fails, or writes nothing, as each case asks. `coldlogic-session-shell` is the real `session-shell.sh` behind a wrapper, so own-checkout and once-per-session behave as in a shell.
- `openspec-files-layout-test.sh` runs the raw script against the real pinned `openspec`, with `HOME` in `$TMPDIR`, and asserts the layout's form, the 13 skills, an empty `HOME`, an unchanged `openspec/config.yaml` and a `git status` showing only what D8 allows. It runs the prune's own functions (D6) on the result, so an `openspec` upgrade that adds a file the prune wouldn't recognise fails the gate rather than quietly leaving worktrees unpruned.

Alternatives rejected:

- *Keep the inline string and test it by entering a shell.* A shell entry inside a session can't write `.claude/skills`, so the interesting cases can't run where the gate runs.
- *A subcommand of `coldlogic-session-shell`.* That script is about what a session does differently; generation also runs in a terminal.
- *Stub test only.* It can't notice a layout change, which is how #144 happened.

### D6. The prune recognises the layout by form, and nothing else under `.agents`

A **skill directory** is a real directory (not a link) whose entries are at most a regular file `SKILL.md` and a real directory `references` holding only regular files named `*.md`. Either may be missing and the directory may be empty: git lists an ignored empty directory, and a failed `openspec init` can leave any prefix of the layout.

Regenerable, by the path git status lists:

| Path | Regenerable only when |
| --- | --- |
| `.agents/skills/openspec*` | a skill directory |
| `.agents/skills/.openspec-target` | a regular file, not a link |
| `.agents/skills` | a real directory holding only the two kinds above |
| `.agents` | a real directory holding only such a `skills` |
| `.claude/skills/openspec*`, a link | its text is exactly `../../.agents/skills/<its own name>` |
| `.claude/skills/openspec*`, not a link | a skill directory (the pre-2.0 form is one) |
| `.claude/commands/opsx` | as today |

A path inside one of these (`.agents/skills/openspec-x/.dev.vars`), which git lists only when the directory isn't ignored as a whole, is not that entry and keeps the worktree, as `.claude/skills/openspec-*/*` does today.

Invariants the code must hold:

- **Never follow a link.** Every test checks `-L` before `-d` or `-f`, and the link rule compares `readlink`'s text with a string. A link is removed as a link; what it points at is never read or judged, so a link out of the worktree can't make the prune delete or bless anything outside it.
- **Exact text, not resolved target.** `../../.agents/skills/openspec-explore/../../../data` resolves outside `.agents` and is refused because it isn't the expected string.
- **Fail towards keeping.** Anything unrecognised returns "would be lost", and the log names the first such path.
- **A dangling link is disposable.** Its text is all there is to lose.
- The existing second clean check just before removal covers a file written after the first check.

Alternatives rejected:

- *Treat `.agents` as a cache by name, like `node_modules`.* It is a shared directory that may hold a project's own ignored work.
- *Require the complete layout (marker, every skill, every link).* The partial layouts of a failed sandboxed init would then keep their worktrees for ever, which decision 3 rules out.
- *Compare contents with what the pinned `openspec` would write.* The prune would need `openspec` and a run of it per worktree; form is enough to say nothing of the developer's is there.
- *Accept a link whose resolved target is inside `.agents/skills`.* Resolution follows other links on the way; text comparison can't be fooled.
- *Check the marker's contents.* The name is specific enough, and a stricter rule adds a way to strand worktrees on a format change.

### D7. Stamp and presence

"Present" is a loop over `.claude/skills/openspec*/SKILL.md` that finds one that exists and can be read: the tests follow the links, so dangling links read as absent and trigger a regeneration, as does the pattern itself when nothing matches. Not `compgen -G`: `writeShellApplication` runs the script under `pkgs.runtimeShell`, a bash built without `compgen`, while `pkgs.bash` in a test derivation is the interactive build that has it. Both test derivations therefore run the script under `pkgs.runtimeShell`. The stamp is written only when `openspec init` exits 0 **and** the skills are then present. That second condition catches a run that succeeded somewhere else (a future default, a scope rule that changed): the stamp stays unwritten and the developer is warned, rather than the task going quiet.

The stamp holds two lines, the store path and the `config` of D1, so a change to the list regenerates as an upgrade does. A stamp an earlier module wrote holds the path alone and reads as stale: each such checkout regenerates once.

### D8. `.gitkeep` files are allowed, by name

`openspec init` writes an empty `.gitkeep` into `openspec/specs` and `openspec/changes/archive` where that directory is empty or missing (`ensureDirectoryAnchor` in `dist/core/openspec-root.js`). They are OpenSpec's own and worth committing, so the spec allows those two and nothing else, and the layout test compares `git status` with the exact expected lines: both files in a fresh project, one where the other directory has content, none where both do. Alternative rejected: *remove what the run created*, which has the script delete files under `openspec/`.

### D9. What the implementation adds to the plan

- The prune's directory checks go through `readable_dir`, which also requires read and search permission. Without either, a directory's entries can't be listed or tested, so it read as empty and disposable; `git worktree remove` then deregistered the worktree before failing. Cases (e9) in `prune-worktrees-test.sh`.
- `adopt.sh` looks for its header before the block that appends to `.gitignore`, not inside it (shellcheck SC2094).
- The stub test's derivation also has `diffutils` and `gnused`, and the adoption test has `fail` and `all_ignored` helpers.
- `adopt-test.nix` runs the real `openspec-files.sh`, with a stub `openspec`, on a repository `adopt.sh` has just set up, then with each of the three skills lines removed or narrowed, which must be refused. So the lines and the probes can't change alone.
- `openspec-files-layout-test.sh` takes `is_clean`, `regenerable` and what they call out of `prune-worktrees.sh` by name and runs them on the generated tree, in place of regular expressions that mirrored them: with adopt's lines, with `.agents` ignored whole, and with a stray file, which must be refused. Running the whole command would need an origin, a merged worktree and stubs for `gh-app` and `lsof`, as `prune-worktrees-test.sh` has.
- The layout test's own `.gitignore` is still a copy of adopt's lines.
- The (e8) cases check the exact path the log names.
- The prune's and the layout test's mutations ran on scratch copies: entering a shell built from a mutated prune could run it on real worktrees.

## Risks / Trade-offs

- [Adopted projects stop generating until someone reruns `adopt.sh` and commits `.gitignore`] → The notice says so on every terminal shell and once per session. Skills already on disk keep working. The PR description lists the step, and the main session can open the follow-ups per project.
- [Rerunning `adopt.sh` appends a second comment header to `.gitignore`] → The script prints the header only when `.gitignore` doesn't already hold its first line.
- [`adopt.sh` untracks a project's own committed skill whose name starts with `openspec`] → Same breadth as the existing `openspec-*` rule; the file stays on disk and the script lists what it untracked. Documented in the README step.
- [A later `openspec` writes a file the form rules don't know] → `openspec-files-layout-test.sh` fails in the gate on the pin bump. Until fixed, the prune keeps such worktrees and logs the path; it never deletes more.
- [`openspec init` needs the network or a writable home in the Nix sandbox, so the layout test can't run] → Task 4.2 establishes this first. If it does, the test is not shipped, the spec's "Tested by" says the layout is unpinned, and the main session files a follow-up. The stub test still covers the task.
- [Redirecting `XDG_CONFIG_HOME` ignores a developer's own OpenSpec `profile`] → Intended: the module's own configuration decides the set (D1), and the stamp covers it.
- [`openspec init` run by hand, with a user's shorter list, removes skills the module generated] → While one skill is left and the stamp matches, the shell doesn't put them back; removing `$DEVENV_STATE/coldlogic-openspec` does.
- [An untracked `.gitkeep` (D8) keeps a merged worktree from being pruned] → Accepted: it fails towards keeping. Committing the two files ends it.
- [Edits a developer made to a pre-2.0 skill in `.claude/skills/openspec-*` are lost: `openspec init` replaces the directory with a link even when it was edited, and says nothing in the shell] → Names starting `openspec` are OpenSpec's. Pinned by the layout test's pre-2.0 case.
- [The temporary directory can't be created inside a sandboxed session] → `openspec init` would fail there anyway, on its own `mkdtemp` and on `.claude/skills`. The developer sees the same "couldn't generate" notice.
- [`openspec init` doesn't replace a checkout's pre-2.0 real directories in `.claude/skills`] → The developer sees "may be out of date" on each terminal shell, and deleting the old generated directories fixes it. Not seen with 1.13.0's files (Open Questions); the manual check in tasks.md is optional.
- [A failed init leaves `.agents/skills/openspec*` behind] → Left alone by the task; they are ignored under the new lines, the prune accepts them, and the next terminal shell completes the layout.
- [A project ignores `.claude/skills/` or `.claude/` as a whole] → The task generates, but git status then lists `.claude/skills/` once, which the prune doesn't recognise, so such worktrees are kept. Not handled here: no adopted project does this, and it fails towards keeping.
- [The notice nags a project that ignores the `.claude` paths for another reason and tracks nothing] → That is the opted-in shape; the fix it names is correct for it.
- [#60's `openspec init --tools none`] → `--tools none` resolves to project scope and writes no skills, so it doesn't conflict with the forced scope. It does call `rememberProject`, so #60 should run it through the same redirect; noted for that change.

## Migration Plan

1. Merge. The update workflow moves each project's pin.
2. Per project: run `scripts/adopt.sh` from a clean tree, commit `.gitignore` (and the untracking, if it lists any), then enter the shell once from a terminal. Until then the shell prints the notice and generates nothing.
3. Worktrees created before step 2 keep whatever they have; the prune now removes them once merged and idle.

Rollback is a revert: the old task comes back, with its old failure modes. Nothing in a project needs undoing, since the new ignore lines are harmless to the old task.

## Open Questions

- Whether `openspec init`, on a checkout holding pre-2.0 generated files nobody edited, removes `.claude/commands/opsx` and replaces the real `.claude/skills/openspec-*` directories with links. OpenSpec tells its own old files by a hash of their contents (`dist/core/shared/generated-fingerprint.js`), so the layout test's fabricated files stand for edited ones: for those it pins that the skills become links, the command stays, and the home, `openspec/config.yaml` and the project's own tracked skill are untouched. It says nothing about unedited files. Answered for one version: an adopted project's git history holds the real files OpenSpec 1.13.0 generated, 12 skill directories and 12 commands. `openspec-files.sh` was run on them with the pinned 2.2.0 in the Nix sandbox, once with and once without that project's 1.13.0 `.agents/skills`, in a scratch derivation that isn't in the repository. Both times it exited 0 with no notice, the 12 directories became links (13 in all, with 13 skills in `.agents/skills`), `.claude/commands` was gone, `HOME` stayed empty and the stamp was written. Not covered: any other 1.x version, and the whole `devenv shell` from a terminal. The manual check for that is optional before merge (tasks.md, Workflow follow-up). It changes no task here: the prune accepts both forms, adopt keeps `/.claude/commands/opsx/` ignored, and the worst case is the "may be out of date" notice until the old directories are deleted by hand.
- Whether to offer a way to remove the skills an earlier unscoped run installed in developers' homes. Nothing here depends on it.
