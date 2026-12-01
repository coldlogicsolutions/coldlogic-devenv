# Proposal

## Why

A developer running several Claude Code sessions in Rex sees sessions called `gentle-marsh` and tabs called `Window e1c63c2c`, and has to open each one to find out which project it is and where its work stands. The session can't be asked to keep a label up to date: that costs context, it forgets, and a sandboxed session isn't meant to reach Rex's socket at all (#178). Hooks run outside the sandbox and already see what the session does, so they can name both without the model's help.

## What Changes

- A new package, `coldlogic-rex-names`, run by hooks in the developer profile. Where `REX_BLOCK` or `rex` is absent it does nothing.
- At session start it names the **Rex session** after the project: the main checkout's directory name, so a worktree gives the project's name.
- It names the **Rex tab** after the stage of the larger work, taken from what the session and its subagents run. The latest event wins:
  - starting `coldlogic:researcher`, `coldlogic:planner`, `coldlogic:planner-plus`, `coldlogic:coder` or `coldlogic:coder-plus` through the Agent tool: `Research #178`, `Planning rex-names`, `Coding rex-names`;
  - `/code-review`, called by the model or typed by the user: `Reviewing rex-names`;
  - `git switch -c <type>/<name>` or `git checkout -b`, behind `devenv shell --`, `git -C` or `env -C` too: the topic becomes `<name>`;
  - `gh-app pr create`: `PR #182 waiting`, the number read from the URL the command prints.
- A name the user chose is never replaced: a label is renamed only when it is Rex's default or the one these hooks last set. The Claude session's own name (`/rename`, `sessionTitle`) is never touched.
- One Claude session names a tab, and one a Rex session, at a time: the first to start, until it ends. A background fork, a headless `claude -p` or a second pane that inherits `REX_BLOCK` leaves the names alone.
- Nothing is asked of the model: no label file, no command for it to run, no text added to its context (this replaces the label file in the issue's description, per its last comment).
- The hooks run in the background, print nothing, always exit 0, and only ever run `rex whoami`, `rex session inspect`, `rex session rename` and `rex window rename`, on the tab that holds the session's own pane.
- README: a row for the package, the hooks in the `devenv.nix` row, and a short section on what the labels mean, what stays stale and how to turn it off (`COLDLOGIC_REX_NAMES=0`).
- `scripts/check.sh`: its comment listing the build-time tests names this package's too. No check is added: the shell build already runs it.

## Capabilities

### New Capabilities
- `rex-names`: naming the Rex session after the project and the Rex tab after the stage of the work, from hooks, without replacing a name the user chose.

### Modified Capabilities

None. The gate's requirement to build the module's packages and run their build-time tests already covers a new package; `session-permissions`, `claude-guard` and `generated-files` are unchanged, since the hooks decide nothing about a tool call and add no sandbox entry.

## Impact

- New: `packages/rex-names.nix`, `packages/rex-names.sh`, `packages/rex-names-test.sh`.
- `devenv.nix` (developer profile): the package, seven hook entries written straight into the generated settings' `hooks` key (devenv's `claude.code.hooks` has no `async` field and no `UserPromptExpansion` event at the locked revision), and one evaluation check that the entries stay in the background.
- `README.md`, and one comment in `scripts/check.sh`.
- State: small JSON files in `~/.local/state/coldlogic/rex` (0700), which the sandbox's write list doesn't cover.
- Runtime dependency: the user's own `rex` on `PATH` (seen working: 0.1.0-preview.25). It is not packaged by the module.
- Every Bash tool call in a session inside Rex starts one short background process; outside Rex it exits before reading its input.
- Sessions read their hooks at start, so running sessions get this after a restart.
