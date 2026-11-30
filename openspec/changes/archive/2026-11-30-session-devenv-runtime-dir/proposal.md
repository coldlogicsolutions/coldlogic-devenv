# Proposal

## Why

In a sandboxed session on Linux, the first `devenv shell` in a new worktree fails: `Failed to create /run/user/1000/devenv-<hash>: Read-only file system` (#163). devenv makes one runtime dir per checkout under `${XDG_RUNTIME_DIR:-/tmp}`, before it evaluates anything, and the sandbox can write neither base. #69 moved the base with `claude.code.env.XDG_RUNTIME_DIR`, but Claude Code 2.1.325 drops that one variable from the settings' `env` (shown by experiment in #163), so the value never reaches a command. macOS hosts only work because the user's dotfiles export the same value session-wide. Every new harness worktree and every isolated subagent is stuck until someone enters the shell by hand outside the sandbox, which the user has ruled out.

Setting the variable for the whole session is not an option on Linux: the user bus and Rex's socket (`/run/user/<uid>/rex/server.sock`) are found through it.

## What Changes

- A `devenv` wrapper joins the developer shell's packages, ahead of the real `devenv` on `PATH`. In a session (the module's one session test) it records the caller's `XDG_RUNTIME_DIR` and starts the real `devenv` with `XDG_RUNTIME_DIR=~/.cache/devenv/run`, a path the sandbox already lets a session write. Outside a session it starts the real `devenv` with the variable untouched.
- Every shell's `enterShell` puts the recorded value back (or unsets the variable, if it was unset), so a command behind `devenv shell --` sees the session's real `XDG_RUNTIME_DIR`. Only devenv itself, and the shell's tasks, ever see the override.
- A nested `devenv` call goes through the wrapper again and keeps the true original, never the override.
- A `SessionStart` hook writes one line to `CLAUDE_ENV_FILE` that puts the wrapper's directory first on `PATH`, so a session that was not launched from the devenv shell gets the wrapper too. It is idempotent, prints nothing and never fails the session.
- `claude.code.env.XDG_RUNTIME_DIR` leaves the generated settings: Claude Code ignores it, and the spec that asserted it tested nothing a command sees.
- `coldlogic-session-shell` gains an `in-session` subcommand, so the wrapper uses the script's existing copy of the session test and no third copy appears.
- The wrapper's and the hook's cases run when their packages build. The gate gains a step that runs the wrapped `devenv` in each fixture with `XDG_RUNTIME_DIR` pointing at a directory it cannot write.
- README: the module table and the adoption note about `XDG_RUNTIME_DIR=$TMPDIR`.

Not in this change: the guard (it matches the words `devenv shell [--quiet|-q] --`, which a wrapper on `PATH` does not change), the sandbox's `allowWrite` list (`~/.cache/devenv` is already there), and the user's dotfiles. The `claude` wrapper changes only by making the base before its refresh, since the sandbox's write entry has no effect while the directory is missing and nothing else makes it on a fresh machine.

## Capabilities

### New Capabilities
- `session-runtime-dir`: where devenv keeps its runtime dir when a Claude Code session runs it, how that override is confined to devenv itself, and how the wrapper that does it gets onto a session's `PATH`.

### Modified Capabilities
- `session-permissions`: "Sessions keep devenv's runtime dirs in the devenv cache" is removed, since it required a settings value Claude Code ignores and its one checkable scenario read that value. A new requirement replaces it: the generated settings hold no `XDG_RUNTIME_DIR`, and the sandbox allows the base the wrapper uses.
- `generated-files`: a new requirement for `coldlogic-session-shell in-session`, through which the `devenv` wrapper asks the existing session test. "One test decides whether the shell is in a session" stays as it is, and stays true: the wrapper holds no copy.
- `gate`: a new requirement for the runtime-dir step, and a scenario on "The gate runs the same from a session, a terminal and CI" for a new worktree's first gate run.

## Impact

- New: `packages/devenv-wrapper.sh`, `packages/devenv-wrapper.nix`, `packages/devenv-wrapper-test.sh`, `packages/runtime-dir-restore.sh`, `packages/runtime-base.nix`, `packages/session-env.sh`, `packages/session-env.nix`, `packages/session-env-test.sh`, `scripts/devenv-wrapper-test.nix`.
- Changed: `devenv.nix` (packages, the hook, a top-level `enterShell`, the settings' `env`, two evaluation checks), `packages/session-shell.sh` and its test (the `in-session` subcommand), `packages/claude-wrapper.sh`, its `.nix` and its test (the base), `scripts/check.sh` (one step per fixture), each fixture's `devenv.nix` (an `enterShell` fragment that step reads), `README.md`.
- Every `devenv` a developer types inside the shell now starts through a small bash script. Outside a session it changes nothing but one bookkeeping variable (`COLDLOGIC_DEVENV_WRAPPERS_RUN`).
- In a session, devenv's runtime dir for a checkout is `~/.cache/devenv/run/devenv-<hash>` on both platforms; from a terminal on Linux it stays `/run/user/<uid>/devenv-<hash>`. Processes started with `devenv up` in one are not visible from the other (design.md, risks).
- A session picks the wrapper up from the `PATH` it was launched with, or from the hook in the settings it read at launch, so running sessions need a restart after the update.
- Projects pick it up with their next `devenv update coldlogic-devenv`.
