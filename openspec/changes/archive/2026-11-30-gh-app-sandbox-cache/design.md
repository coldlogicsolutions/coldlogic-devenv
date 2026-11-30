# Design

## Context

See proposal.md for the fault. What shapes the fix:

- go-gh's `CacheDir()` is `$XDG_CACHE_HOME/gh` when the variable isn't empty, else `~/.cache/gh` (read in `pkg/config/config.go` while planning). An empty value counts as unset; a relative one is used as it is. gh has no option or other variable for it.
- `gh run view --log` and `--log-failed` keep `run-log-<id>-<start>.zip` there, and reuse it; the HTTP cache is there too. The archive is downloaded before the cache entry is created, so the network side already works in a sandbox (as given by the researcher; the issue's error is the `open` of the cache entry).
- `packages/gh-app.sh` mints the token once (`gh-app-token`, line 386) and exports `GH_TOKEN` (line 391). Every `gh` call that carries the token comes after that line. The `gh` calls before it print help only (`pr review --help`, `pr create --help`) and cache nothing.
- `gh-app-token` keeps the installation id in `${XDG_CACHE_HOME:-$HOME/.cache}/coldlogic-ai`, and already only warns when it can't write it.
- In a sandboxed session `TMPDIR` is `/tmp/claude-<uid>`, mode 0700, shared by the user's sessions (as given). Outside one, `TMPDIR` may be unset, and `/tmp` is shared with other users.
- The wrapper's `runtimeInputs` are `gh-app-token` and `gh`; `stat`, `mktemp` and `mkdir` would come from the caller's PATH, BSD's on macOS.

## Goals / Non-Goals

**Goals:**

- `gh-app run view --log` works in a sandboxed session, with no change to the sandbox.
- No change at all where gh's cache works today.
- The replacement cache can't be one somebody else prepared.
- This can never fail a `gh-app` call or put a byte on stdout.

**Non-Goals:**

- Moving `gh-app-token`'s installation cache. It warns and carries on.
- Clearing the replacement cache. It lives and dies with `TMPDIR`.
- An allow rule for `gh-app run view` (see Open Questions).
- Plain `gh` in a session: the guard and the conventions point sessions to `gh-app`.

## Decisions

### 1. One block, straight after `export GH_TOKEN`

One exported variable there covers every token-bearing `gh` call, including the `exec gh "$@"` at the end, and comes after the only `gh-app-token` call, so the token stand-in in the tests can show it saw the caller's value.

- *Rejected: `XDG_CACHE_HOME=... gh` on each call.* There are many call sites, and the next one added would be missed.
- *Rejected: only for `run view`.* The HTTP cache is in the same directory; reading gh's words to guess which commands cache is the kind of parsing this script already has too much of.

### 2. Only when gh's own cache can't be written, found by making a file

`gh_cache_writable` walks up from gh's cache directory to the nearest path that exists, and makes and removes one file there with `mktemp` (`.gh-app-probe.XXXXXX`). The path gh would use is computed as go-gh computes it: an empty `XDG_CACHE_HOME` is unset, a relative one is tested as written, from the current directory, which is also gh's.

- *Rejected: `[ -w ]`.* It asks `access(2)`, which a sandbox may answer differently from `open(2)` (macOS's Seatbelt denies at the open). The probe asks the question gh will ask.
- *Rejected: `mkdir -p` of gh's cache directory as the test.* It would leave `~/.cache/gh` behind on machines where gh never cached anything.
- *Rejected: always overriding.* Terminals and hooks would lose the shared cache, and its reuse of logs between calls.
- *Rejected: detecting the sandbox from the environment.* There is no documented signal, and the cause is the unwritable directory, wherever it comes from (a read-only home has the same fault and gets the same fix).
- *Rejected: running gh, and running it again elsewhere when it fails on the cache.* It would repeat commands that aren't safe to repeat (`pr create`), and means reading gh's error text.

A nearest existing path that isn't a directory (a file, a dangling link) counts as unwritable: gh's `MkdirAll` fails there too.

### 3. `${TMPDIR:-/tmp}/gh-app-cache-<uid>`, checked with one `lstat`

`mkdir -m 700` without `-p`, its failure ignored, then `stat -c '%F:%u:%a'` on the path (GNU `stat` doesn't follow a link), accepted only as `directory:<EUID>:700`, a setgid or sticky digit before the `700` allowed. Creating and checking are separate so two calls racing to create it both end at the same check. One `stat` reads type, owner and mode from one inode, so there is no gap between a link test and an owner test. The uid in the name keeps users apart in a shared `/tmp`. A `TMPDIR` that isn't absolute is refused: gh's children run in other directories and would each resolve a relative cache elsewhere.

- *Rejected: `mktemp -d` per call.* Nothing would be reused, and `exec gh` leaves nobody to remove it.
- *Rejected: repairing the mode with `chmod 700`* (as `session-env.sh` on `fix/session-devenv-runtime-dir` does for its base). While the directory was open, anyone could have put a log archive or an HTTP response in it, which gh would replay as GitHub's. Refusing is the only answer that doesn't trust the contents.
- *Rejected: `~/.cache/gh` in the sandbox's `allowWrite`* (the issue's first option). A session could then write the cache the user's own unsandboxed `gh` reads back.
- *Rejected: `[ -L ]`, `[ -d ]`, `[ -O ]` and `ls -ld`, to need no `stat`.* Four looks at a path that can change between them, and `ls` output to parse.

### 4. `coreutils` in the wrapper's `runtimeInputs`

`writeShellApplication` puts `runtimeInputs` first on PATH, so `stat -c` is GNU's on macOS as on Linux. The raw script, run by the tests, uses the PATH's: the build's `nativeBuildInputs` has `coreutils`, and so has the developer shell (`devenv.nix`). With a `stat` that doesn't know `-c` the check fails closed: no override, a warning.

### 5. Refused means warn and carry on

No override, one line on stderr, and gh runs: it fails as it does today if it needs the cache, and works if it doesn't (most commands). The warning names gh's cache directory, the replacement, and what `stat` found. Each warning's `echo` is in a subshell that ends `|| true`: with stderr closed it fails, and with its reader gone it raises SIGPIPE, and either would end `gh-app` before gh ran.

### 6. Tests that are honest for any user

The build may run as a user for whom mode bits deny nothing. So no case relies on a permission to make something unwritable:

- "gh's cache can't be written" is a regular file where a directory should be (`HOME`, or a parent of `XDG_CACHE_HOME`): `ENOTDIR`, for root too.
- Mode 0755, a link and a file are what `lstat` reports, whoever asks.
- "Another user's" is a `stat` stand-in first on the case's PATH that reports another uid; a real one can't be made in a build.
- "Nowhere to make it" is a `TMPDIR` whose parent doesn't exist: `ENOENT`.
- A refused open is also a `mktemp` stand-in that fails in a home that can be written: it tells the probe from `[ -w ]` for any user.
- Two cases are skipped, with a `skip` line each, when the test runs as uid 0: a read-only directory (mode 0555), the nearest thing to the sandbox's refusal, and a missing directory in `/`. In the second, stand-ins for `mktemp` and `mkdir` make nothing, so nothing is left in `/` through them, whoever runs it.

Without the block, every "override" check fails (gh sees the caller's value); with the block before the token call, the "token saw the caller's value" checks fail.

## Risks / Trade-offs

- [gh's children (git, a pager, an editor, an extension) inherit `XDG_CACHE_HOME`] → Only when the caller's cache couldn't be written anyway, so nothing they'd have cached is lost; what they write lands in a private 0700 directory. git uses the variable only for the `credential-cache` socket.
- [Sandboxed sessions of one user share the replacement cache, so one can plant an entry another replays] → They share `TMPDIR` and the worktrees already; it is one trust level. The user's unsandboxed `gh` never reads it while its own cache is writable, which is the boundary that matters.
- [A hook or `coldlogic-prune-worktrees` now makes and removes a probe file per `gh-app` call] → One `mktemp` and one `rm`, in a directory gh writes anyway; nothing is left. If the process is killed between the two, an empty `.gh-app-probe.*` file stays.
- [The path is swapped between the check and gh's use] → Needs write access to `TMPDIR` itself: the user's own 0700 directory in a session, or a sticky `/tmp`, where only the owner can rename the entry. A world-writable `TMPDIR` without the sticky bit isn't defended.
- [App-token responses for private repositories sit in the replacement cache] → Mode 0700 and the user's; the same data is in `~/.cache/gh` today.
- [The cache grows with every log read] → It is under `TMPDIR`, cleared with it. See Open Questions.
- [macOS isn't checked here: that the probe is denied under Seatbelt, and that `TMPDIR` there is what it is on Linux] → The issue's error shows the open denied in that very directory; a live check on macOS is listed in the tasks' follow-up. If the probe wrongly succeeded, behaviour would be today's, not worse.
- [In a refused state the warning repeats on every call] → Accepted: it names the directory to remove, and the state needs a hand to fix.

## Migration Plan

None. Projects get it with their next `coldlogic-devenv` update; rollback is reverting the commit. A leftover `gh-app-cache-<uid>` directory is harmless.

## Open Questions

- Should `gh-app run view *` (and `run list *`) join the module's allow list, so reading a log doesn't prompt? It is a `session-permissions` change, not needed for this fix.
- Should anything prune old `run-log-*.zip` files from the replacement cache, or is `TMPDIR`'s own lifetime enough?
