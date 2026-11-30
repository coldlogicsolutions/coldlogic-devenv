# Design

## Context

See proposal.md for the failure and why a session-wide value is ruled out. What shapes the design, with how each fact was established:

**Checked for this change, by reading or running**

- devenv's module, at the revision `devenv.lock` pins (`8566ba5`, `src/modules/top-level.nix`): `devenv.runtime` defaults to `<base>/devenv-<7 hex of sha256 of the dotfile path>`, with `base = builtins.getEnv "XDG_RUNTIME_DIR"` when non-empty and `/tmp` otherwise. Its comment says to keep it in step with `resolve_runtime_dir` in the Rust core. `env.DEVENV_RUNTIME` is that path. devenv's own `enterShell` fragment, placed with `lib.mkBefore`, runs `mkdir -p <runtime>` and `ln -snf <runtime> .devenv/run`. `config.enterShell` is the shell's `shellHook`.
- An `export` and an `unset` in `enterShell` both reach the command behind `devenv shell --quiet --` (devenv 2.4.0, a throwaway project: a variable exported there was printed by `printenv`, one unset there was absent). So the shell can put a variable back, including back to unset.
- devenv makes its own runtime dir 0700 (`/run/user/1000/devenv-c592fc3` is `drwx------`). `~/.cache/devenv/run` exists on this host as 0755, empty, left by #69.
- `devenv.nix:659` sets `claude.code.env.XDG_RUNTIME_DIR`; `devenv.nix:932-944` already allows sandbox writes to `~/.cache/devenv`. The generated settings name no runtime dir apart from that `env` entry (grep of the main checkout's `settings.json`, `.mcp.json` and `.pre-commit-config.yaml`).
- `packages/claude-wrapper.sh` finds the real `claude` past itself with `-ef` and a list of wrappers already run (`COLDLOGIC_WRAPPERS_RUN`), and its refresh unsets `CLAUDECODE`, `COLDLOGIC_DEVENV_SESSION` and every `DEVENV_` variable before it runs `devenv`. `packages/claude-wrapper.nix` has no `runtimeInputs`, so nothing joins the `PATH` of what it starts, and names `git`, `mktemp` and `rm` by store path.
- `packages/claude-guard.py` (`plain_commands`) unwraps on the words `devenv shell [--quiet|-q] --` and refuses a first word holding `=`. A wrapper found through `PATH` changes none of that; an inline `XDG_RUNTIME_DIR=` prefix would lose the allow.
- `scripts/check.sh` runs `devenv build shell` four times at the root and, per fixture, `devenv --profile <p> build shell` twice and `devenv --profile ci shell --quiet -- ...` once. CI runs the script directly, with no devenv shell around it (`.github/workflows/check.yaml`).
- The session test exists in two places by spec (generated-files, "One test decides whether the shell is in a session"): `inSession` in `devenv.nix` and `in_session` in `packages/session-shell.sh`.
- Claude Code's hooks reference: `CLAUDE_ENV_FILE` is available to `SessionStart`, `Setup`, `CwdChanged` and `FileChanged` hooks; "each Bash command runs the file's contents as shell code before the command itself", and the documented example changes `PATH`; plain-text stdout of a `SessionStart` hook is added to Claude's context; a `SessionStart` hook can't block, and runs again on `resume`, `clear`, `compact` and `fork`.

**Taken from the researcher or the issue, not re-checked**

- devenv's Rust core creates the runtime dir before any Nix evaluation and has no narrower override (flag, yaml key or variable); it doesn't read `DEVENV_RUNTIME`.
- Claude Code 2.1.325 drops `XDG_RUNTIME_DIR`, and only that variable, from a settings file's `env` (#163's `claude -p` experiment).
- A session launched from the devenv shell has the shell's packages ahead of `~/.nix-profile/bin` on `PATH`.
- An `allowWrite` entry for a path that doesn't exist has no effect on Linux, so `/run/user/<uid>/devenv-*` can't be allowed.

**Assumed, and to be settled by the live verification (tasks 8)**

- Whether the `PATH` line from `CLAUDE_ENV_FILE` reaches a subagent's Bash calls and survives EnterWorktree, and whether the file persists across resume, clear and compact. The docs say neither.
- How devenv's evaluation cache behaves when `XDG_RUNTIME_DIR` alternates between two values for one checkout.

The sandbox was off while this was planned, so nothing above says anything about sandbox behaviour.

## Goals / Non-Goals

**Goals:**

- A sandboxed session's first `devenv shell` works in any checkout, worktree or fixture, with no manual step, on Linux and macOS.
- Only devenv itself sees the override. A session's commands, behind `devenv shell --` or not, keep the real `XDG_RUNTIME_DIR`.
- A test that fails when the override stops reaching devenv, which the old spec lacked.

**Non-Goals:**

- Moving a terminal's runtime dirs, or making a session and a terminal share one.
- Changing the guard or the sandbox lists, or the `claude` wrapper beyond making the base (decision 5).
- Removing the dotfiles' macOS export of `XDG_RUNTIME_DIR` (another repository; see open questions).
- Making a session started before this change work without a restart.

## Decisions

### 1. A `devenv` wrapper on `PATH`, not a wider or narrower override

`packages/devenv-wrapper.sh`, built by `packages/devenv-wrapper.nix` as a package whose only `bin` entry is `devenv`, added to the developer profile's `packages` beside `claude-wrapper`. Its logic, in order:

1. Find the real `devenv`: the first executable file named `devenv` in a non-empty `PATH` entry that is neither this script (`-ef`) nor a path in `COLDLOGIC_DEVENV_WRAPPERS_RUN`. None: one `coldlogic:` line on stderr, exit 127.
2. Add its own path to `COLDLOGIC_DEVENV_WRAPPERS_RUN` (unless already there) and export it.
3. Ask `coldlogic-session-shell in-session`. Any exit code but 0: `exec` the real `devenv` with the arguments.
4. `HOME` unset or empty: `exec` the real `devenv` unchanged.
5. `base="$HOME/.cache/devenv/run"`. Check and prepare it (decision 5). Unusable: one line on stderr, `exec` the real `devenv` unchanged.
6. Record the original (decision 3), `export XDG_RUNTIME_DIR="$base"`, `exec` the real `devenv` with the arguments.

Like `claude-wrapper.nix` it has no `runtimeInputs`, and names what it needs by store path: `mkdir` and `chmod` from coreutils, and `coldlogic-session-shell`. It never names a devenv: the developer's own, with its evaluation cache, is the one on `PATH`.

*Alternatives rejected:*

- **`XDG_RUNTIME_DIR` for the whole session**, from `coldlogic-claude` or the `claude` wrapper. Works for devenv, and breaks everything that finds the user bus or Rex's socket through the variable. Settled by the user.
- **Override only when the caller's value is unwritable.** The dir would then depend on whether the sandbox is on, and change under a running session when it is turned on or off. One value per session, sandbox on or off.
- **Keep the settings `env` value.** Claude Code drops it. Nothing the module does can change that.
- **Allow `/run/user/<uid>/devenv-*` in the sandbox.** The sandbox takes no globs and ignores entries for paths that don't exist yet; allowing all of `/run/user/<uid>` opens the control sockets there.
- **Create each worktree's dir from a hook outside the sandbox** (`WorktreeCreate`, or `SessionStart`). The hash is of the `.devenv` path, so every worktree and every `tests/fixtures/*` in it needs one, a hook would have to reproduce devenv's hash, and a fixture directory entered later would still fail. It also fixes nothing on macOS, where the base is `/tmp`.
- **A command prefix (`XDG_RUNTIME_DIR=... devenv shell ...`).** The guard gives no allow to a command that starts with an assignment, and a subagent in ducktape already did this unasked; it isn't an approved form.
- **Rewrite the command in the guard hook.** The guard decides; it doesn't edit commands, and nested `devenv` calls inside `scripts/check.sh` never pass through it.
- **A shell function or alias from `CLAUDE_ENV_FILE` instead of a file on `PATH`.** A function doesn't reach `devenv` run by a script (`scripts/check.sh`), which is where the fixtures' calls come from.

### 2. The session test is asked for, not copied

The wrapper runs `coldlogic-session-shell in-session`, a new subcommand that exits 0 inside a session, 1 outside, and prints nothing. The spec allows the test in two places; a third copy in the wrapper would be the first thing to drift. The wrapper's build-time cases run against the real `session-shell.sh`, so the pair is tested together. Only exit 0 means "session": a helper that crashes leaves devenv running as it would without the wrapper, which fails loudly in a sandbox instead of silently moving a terminal's runtime dir.

The restore (decision 4) doesn't use the session test at all. It acts on the wrapper's record, so it can't disagree with the wrapper about whether this is a session.

*Alternative rejected:* passing `inSession` from `devenv.nix` into the wrapper as text. The cases run against the raw script, which would then need a default of its own: a copy after all.

*Alternative rejected:* inlining the test in the wrapper, which saves one process per call. The spec allows one definition on the Nix side and one in the script, and no third.

*Consequence, accepted:* an IDE extension's terminal sets `CLAUDECODE` with no session running. The test counts it as a session, as it does for the file tasks today, so `devenv` typed there keeps its runtime dir under the cache. See risks.

### 3. One variable records the original, and the override is never recorded over it

`COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR` holds `unset`, or `set:` followed by the value (so `set:` alone is "set and empty"). One variable can't be half-written the way a value-plus-flag pair can.

The wrapper records the caller's current state, except when `XDG_RUNTIME_DIR` already equals `base` **and** the variable already holds a well-formed record; then it leaves the record alone. That one rule covers every case:

| Caller's `XDG_RUNTIME_DIR` | Existing record | Result |
|---|---|---|
| `/run/user/1000` | none | `set:/run/user/1000` |
| unset | none | `unset` |
| empty | none | `set:` |
| `base` | `set:/run/user/1000` | kept: a nested call in a shell that didn't restore (an older module, or a second wrapper in the chain) |
| `/b` | `set:/a` | `set:/b`: the shell restored, or the value changed; the record is stale |
| `base` | none | `set:<base>`: the login session exports it (the dotfiles, on macOS) |
| `base` | malformed | `set:<base>` |

*Alternative rejected:* "record only if no record exists". A stale record from an outer call would then win over a value that changed since.

### 4. The shell restores, at the top level of the module, from a file with its own cases

`packages/runtime-dir-restore.sh` is a fragment read into a top-level `enterShell` in `devenv.nix` (outside `profiles.developer.module`, so every profile's shell has it). It is `lib.mkOrder 501`: after every `mkBefore` fragment (500), devenv's own among them, which makes the runtime dir and the `.devenv/run` link from the evaluated path, and before every fragment ordered later, so a project's plain fragment (1000) and a `mkAfter` one see the session's value. Nothing orders it against another 501, and another `mkBefore` fragment sees the override. With no order, or `mkAfter`, a fixture's plain fragment saw the override (tasks 6.3). It acts only when the record is well-formed and `XDG_RUNTIME_DIR` equals the base, `HOME` and the path `packages/runtime-base.nix` defines, which is the one definition for the wrapper too: it sets or unsets `XDG_RUNTIME_DIR` from the record. Otherwise it leaves the variable alone. Either way it unsets the record, so a stale or malformed one never reaches a command. It prints nothing, defines no function and leaves no variable behind, and is safe under `set -u`.

Top level, not the developer profile: the gate enters fixtures' `ci` shells from inside a session, and a project's gate runs in `ci` too. A command there should see the real value as well. It also lets the gate's new step use the `ci` shell, which has none of the developer profile's tasks (plugin install, session linking) to run in a fixture.

Unsetting the record after the restore keeps the environment a command sees identical to the session's own, plus `DEVENV_RUNTIME` and the rest of devenv's variables. A nested `devenv` then records afresh (row 1 of the table).

`DEVENV_RUNTIME` stays the path under the cache: it is the dir devenv made, and what processes in the shell should use.

*Projects where `enterShell` output, direnv or `devenv print-dev-env` matter:* the fragment is silent. Outside a session nothing recorded an original, so it does nothing. Under direnv, the wrapper's variables exist only in the `devenv print-dev-env` process, not in the shell that evaluates its output, so the fragment does nothing there either; the dev environment itself carries no `XDG_RUNTIME_DIR`, only `DEVENV_RUNTIME`.

*Alternatives rejected:*

- **Don't restore; let commands behind `devenv shell --` see the override** (what #69 intended). Breaks the bus and Rex for exactly the commands the conventions route through devenv.
- **Restore in the developer profile only.** Leaves `ci` shells entered from a session with the override.
- **Restore keyed on the session test.** A second decision about the same fact, which could disagree with the wrapper's.
- **An inline snippet in `devenv.nix`.** Untestable at build; a file can be sourced by the wrapper's cases.

### 5. The base is made private before devenv sees it

In a session the wrapper runs `mkdir -p -m 700` for a missing base, and `chmod 700` on an existing one it owns. It refuses a base that is a symbolic link, not a directory, or not owned by the user (`-L`, `-d`, `-O`): it says so and starts devenv unchanged. Threat: runtime dirs hold sockets (process-compose, databases), and the base sits in a directory the sandbox lets a session's own commands write. devenv's own dirs are 0700 already; the base's mode stops other local users listing them, and the type and owner checks stop a redirected base from being followed silently. This is hardening against a mistake, in the module's usual sense, not a boundary: anything that can write `~/.cache/devenv` is already inside the sandbox's trust.

Outside a session the wrapper touches nothing on disk.

The base must also exist before a sandboxed session's first command: on Linux the sandbox's `allowWrite` entry for `~/.cache/devenv` has no effect while that doesn't exist, so on a fresh machine the wrapper's `mkdir` would fail and #163 recur. Nothing else makes it. devenv's per-user directory is the data home, and the runtime dir is the only other one it makes outside the project (`devenv-core/src/paths.rs`, `resolve_home` and `resolve_runtime_dir`, at the locked revision); devenv 2.4.0 run with an empty scratch home, in a fixture's `ci` shell and outside a session, made `~/.local/share/devenv` and no `~/.cache/devenv`; `devenv.nix` names the path only in `allowWrite`. So two places outside the sandbox make it, 0700, silently, and leave alone a base that is a link, not a directory or another user's:

- the `claude` wrapper, just before its refresh, so outside a session, in a devenv project, and for a command that can start a session. It runs before Claude Code, so before any sandbox;
- the `SessionStart` hook (decision 6), for sessions the wrapper didn't start. Whether the sandbox reads `allowWrite` before or after that hook isn't known (task 8.14). If before, the first session on a fresh machine that the `claude` wrapper didn't start fails as in #163, and the next one works, since the hook has made the base.

A base deleted while a session runs isn't covered.

### 6. A `SessionStart` hook puts the wrapper on `PATH`

`packages/session-env.sh`, built as `coldlogic-session-env` with the wrapper's `bin` directory baked in, registered as `claude.code.hooks.coldlogic-session-env` with no matcher (every source). It appends one line to `$CLAUDE_ENV_FILE`:

```
case ":${PATH-}:" in *:<dir>:*) ;; *) export PATH=<dir>${PATH:+:$PATH} ;; esac
```

- **Idempotent twice over.** The hook skips the append when the file already holds exactly that line (resume, clear, compact, whichever of "same file" or "new file" Claude Code does). The line itself is a no-op once the directory is listed, so running it before every command costs a `case`.
- **Never breaks the session.** No `set -e`; every step is guarded; it reads no stdin; it exits 0 on every path; it prints nothing, since a `SessionStart` hook's stdout becomes context and its stderr a notice.
- **Appends, never truncates**, so other hooks' lines stay.
- Builtins, plus one `mkdir` or `chmod` of the base (decision 5), named by store path like the wrapper's (no `runtimeInputs`). It runs under `timeout`, 2 seconds and then killed, with no stdin and its output dropped, so it can't hold up, fail or print in a session start. The line is written whatever it does.

A session launched from the devenv shell already has the wrapper through the profile's `bin`; the hook then adds the same file under a second name, which the wrapper's `-ef` test handles. A session whose settings come from an older or newer module than a worktree's shell gets two different wrappers on `PATH`; `COLDLOGIC_DEVENV_WRAPPERS_RUN` keeps them from starting each other in a loop, and rule 3 keeps the original through the chain.

*Alternatives rejected:*

- **Rely on `PATH` inheritance alone.** Sessions started from a plain terminal, the desktop app or an IDE never had the shell's `PATH`. The user requires no manual step.
- **Export `XDG_RUNTIME_DIR` from `CLAUDE_ENV_FILE`.** That is the session-wide override again.
- **Install the wrapper into the user's profile.** The module writes nothing outside the project and the caches.

### 7. Tests where the old spec had none

- `packages/devenv-wrapper-test.sh` runs when the wrapper builds, against the raw script, the raw `session-shell.sh` and the restore fragment, with a stand-in `devenv` that records its arguments and environment (tasks 3.2).
- `packages/session-env-test.sh` runs when the hook builds (tasks 5.2).
- The gate gets one step per fixture that builds the wrapper itself (`scripts/devenv-wrapper-test.nix`, from the pinned nixpkgs, as `adopt-test.nix` is built), since CI has no devenv shell around the gate and so no wrapper on `PATH`. It runs the real devenv through it with `XDG_RUNTIME_DIR` naming a 0555 directory and the marker set, and checks what the command and a plain `enterShell` fragment in the fixture see. The `ci` profile, for the reasons in decision 4. `HOME` is a scratch directory there, so the step leaves no runtime dir in the real cache; the XDG directories keep Nix's and devenv's caches where they are. The step spells the base out instead of reading `packages/runtime-base.nix`, so it is an independent check of that file.
- Two Nix assertions: the wrapper is in `config.packages`; the generated settings don't contain `config.devenv.runtime`.

The second assertion guards a quiet failure: a session evaluates with the override and a terminal without, so settings that embedded the runtime dir would differ between the two and `coldlogic:generated-files-stale` would report the settings link as stale in every session. Today nothing embeds it. The check sits beside `memorySettingsCheck`, in the one task that may read the generated settings without recursing.

## Risks / Trade-offs

- **`devenv up` in a terminal, queried from a session (Linux).** The terminal's processes live under `/run/user/<uid>/devenv-<hash>`, the session's `devenv` looks under `~/.cache/devenv/run/devenv-<hash>`, so `devenv processes` and anything using `$DEVENV_RUNTIME` in a session don't see them, and the reverse. → Stated in the README. A session that needs processes starts its own. Before this change a session in a new worktree couldn't run devenv at all, so nothing that worked is lost there; in the main checkout a session loses sight of a terminal's processes. On macOS hosts with the dotfiles export both already share one base.
- **The `.devenv/run` link flips** to whichever of terminal and session entered the shell last, because devenv's `enterShell` rewrites it. → The module reads neither the link nor `DEVENV_RUNTIME` (grep). `DEVENV_RUNTIME`, which each shell sets for itself, is the reliable name; the README says to use it. Consuming projects weren't checked: see open questions.
- **The evaluation cache sees two values.** `devenv.runtime` reads `XDG_RUNTIME_DIR` with `builtins.getEnv`, so a checkout used from both a terminal and a session is evaluated with two inputs, and its shell derivation differs between them (`DEVENV_RUNTIME`). Whether devenv keeps both results or re-evaluates on each change isn't known. → Measured in the live verification (task 8.9). The cost, if it re-evaluates, is seconds per switch between terminal and session in one checkout, not a failure. Worktrees a session creates are only ever evaluated with the override.
- **Stale settings notice from the two evaluations.** → The second assertion in decision 7 fails evaluation before it can happen.
- **Worktrees and projects on older pins.** Three mixes. (a) New session, worktree whose `devenv.nix` predates the change: the session's wrapper still overrides, so the shell is entered; nothing restores, so commands behind `devenv shell --` there see the override, as #69 intended. (b) Old session, new module in the worktree: no wrapper on the session's `PATH` or in its hooks, so it fails as today until the session is restarted. (c) A project that hasn't run `devenv update coldlogic-devenv`: unchanged. → The README and the tasks say a restart is needed; (a) degrades to today's macOS behaviour, not to a failure.
- **The wrapper shadows the real `devenv` in a project's own tooling.** `command -v devenv` names the wrapper, and every call pays one bash start and one helper start (milliseconds). → It `exec`s the real one with the same arguments, streams and directory, adds nothing to `PATH`, and outside a session sets one bookkeeping variable only. Tooling that needs the real binary's path can read it past the wrapper, as the wrapper does. If the real `devenv` is missing it says so and exits 127, the shell's own answer.
- **IDE terminals count as sessions** (`CLAUDECODE` set, no session). `devenv` typed there uses the cache base, and a `devenv up` there isn't visible from a plain terminal. → Same test as the file tasks, on purpose: a narrower one could run devenv's link step in a sandbox (#68). Documented.
- **`~/.cache/devenv/run` permissions.** → Decision 5.
- **Unix socket path length.** `sun_path` is 108 bytes on Linux and 104 on macOS. The dir is `$HOME/.cache/devenv/run/devenv-<7 hex>`: `len($HOME) + 34` bytes, against 30 for `/run/user/1000/devenv-<7 hex>`. With a 13-byte home that leaves 57 bytes for the socket's own path below the dir on macOS and 61 on Linux, 17 fewer than under `/run/user/1000`. #69's design measured the longest full socket path devenv made under this base at about 70 bytes on macOS; that wasn't re-measured, and a project's own services may nest deeper. → No code. The README names the limit and the arithmetic, so a long home path or a deep socket is recognised when it fails. `~/.cache/devenv` rather than a shorter new directory keeps the sandbox's write list unchanged.
- **`CLAUDE_ENV_FILE` may not reach subagents or survive EnterWorktree.** → The live verification tests both (8.3, 8.4, 8.8). Sessions launched from the devenv shell don't depend on it. If it falls short, sessions launched elsewhere keep today's failure in those two places only, and the open question below decides what to add.
- **Tasks and `mkBefore` fragments see the override.** A fragment ordered at 500 or before runs before the restore. devenv runs the shell's tasks from its own process, before the restore, so `coldlogic:*` tasks have `XDG_RUNTIME_DIR` under the cache. → None of them uses the bus or the variable (read through). A project task that needs the bus in a session would not find it; it can read the record, which is still set at that point. Processes started by `devenv up` see the override too, for the same reason: devenv starts them, not the shell. The gate covers neither: its steps run a command and an `enterShell` fragment in a `ci` shell, with no task of their own and no processes.
- **A `devenv` started by absolute path, or with `PATH` reset, bypasses the wrapper** and fails in a sandbox as today. → Accepted; nothing in the module does this.
- **Root can write a 0555 directory**, so the gate step can't show the override matters there. → It still checks both values; CI runs as an ordinary user.

## Migration Plan

1. Merge. The cache job builds the new packages.
2. In each checkout that uses the module: `devenv update coldlogic-devenv` (this repository: pull main), then one `devenv shell` from a terminal, or `claude` through the wrapper, to regenerate the settings with the hook.
3. Restart every running session: `PATH`, hooks and settings are read at launch.
4. Rollback: revert the commit. The record variable and the base directory are inert without the wrapper; `~/.cache/devenv/run` can stay.

Testing before merge: start a session from a linked worktree that has the change checked out (tasks 8.1). A session's module, settings and hooks come from the checkout it starts in, and the guard treats a session rooted in a linked worktree like any other. The main checkout stays on main.

## Open Questions

- If `CLAUDE_ENV_FILE` turns out not to reach a subagent's commands or a worktree entered with EnterWorktree, what covers sessions not launched from the devenv shell? Candidates: a `CwdChanged` hook writing the same line (the docs give that event the file too), or accepting the gap for those sessions. Deferred until tasks 8 show whether there is a gap; the main path doesn't depend on it.
- Should the dotfiles stop exporting `XDG_RUNTIME_DIR` on macOS once this is verified there? With it, this change works (table row 6) but a macOS session's commands keep seeing the cache path. Another repository, and the user's call.
- Does any consuming project read `.devenv/run` or expect a session and a terminal to share `DEVENV_RUNTIME`? Not checked; the module doesn't.
