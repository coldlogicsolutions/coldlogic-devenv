# Proposal

## Why

In a sandboxed session `gh-app run view <id> --log` exits 1: gh downloads the log, then can't create its cache entry, because `~/.cache/gh` isn't in the sandbox's write list (coldlogicsolutions/coldlogic-devenv#177). The job log is how a session confirms what CI ran, and how it reads a failed run; a green check alone doesn't show it.

## What Changes

- `gh-app` gives the `gh` it runs a cache directory it can write, when gh's own can't be written: it sets `XDG_CACHE_HOME` to a private per-user directory under `${TMPDIR:-/tmp}`, after the token is minted, so `gh-app-token` keeps its installation cache where it is.
- Where gh's own cache can be written (a terminal, a hook, `coldlogic-prune-worktrees`), nothing changes: gh keeps the shared cache.
- The replacement directory is used only when it is a real directory of the user's with mode 0700. Otherwise `gh-app` warns on stderr and runs `gh` as before; it never fails for this, and never prints on stdout for it.
- The sandbox's write list does not change. `~/.cache/gh` stays unwritable from a session: it is the cache the user's unsandboxed `gh` reads and replays.
- The `gh-app` wrapper gets `coreutils` in its `runtimeInputs`, so `stat`, `mktemp` and `mkdir` are GNU's on macOS too.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `gh-app`: two requirements added, on when gh's cache moves and on what makes the replacement directory usable. No existing requirement changes.

`session-permissions` is not changed. Its scenario "Reading a CI log" says the sandbox lets `gh run view --log` reach the Actions results service and its storage; that is about the network and stays true (the download succeeds today; only the cache write fails).

## Impact

- `packages/gh-app.sh`: one block after `export GH_TOKEN`, and a header paragraph.
- `packages/gh-app.nix`: `pkgs.coreutils` in the wrapper's `runtimeInputs`.
- `packages/gh-app-test.sh`: the stand-ins record `XDG_CACHE_HOME`; `run` sets `HOME`, `TMPDIR` and `XDG_CACHE_HOME` per case; a new case (n).
- `README.md`: the `packages/gh-app.nix` row.
- Callers: `gh`'s children (git, a pager, an extension) inherit the variable when it is set. Hooks and `coldlogic-prune-worktrees` run `gh-app` outside the sandbox and are unaffected, at the cost of one probe file made and removed per call.
- Closes coldlogicsolutions/coldlogic-devenv#177.
