# Tasks

Make only the edits below, at the anchors named, with Edit and Write. Find each anchor by its text; line numbers are from `0ee538e` and may have moved. Don't reformat or reorder anything else.

`devenv` below is the session's `devenv` wrapper. The tests by hand: `devenv shell --quiet -- bash packages/gh-app-test.sh packages/gh-app.sh`. It prints an `ok` or `FAIL` line per check and ends `N passed, M failed`. To keep the output, redirect it to `"$TMPDIR/gh-app-test.log"` and read the end; don't pipe it.

The block in 1.2 was run while planning as a stand-alone prototype, through each state case (n) names, with the results the tasks state. It was not run inside `gh-app.sh`, and not through shellcheck (the developer shell has none; the gate does). If a result differs from what a task says, stop and report it; don't adjust the check to fit.

## 1. The cache directory

Do 1.1 first: its new checks fail until 1.2 is in, which shows they test something.

- [x] 1.1 `packages/gh-app-test.sh`: record the variable, set each case's environment, add case (n). Verify: run against the unchanged `gh-app.sh`; every earlier `ok` line is still `ok`, and the only `FAIL` lines start `(n)` and are the ones that expect the directory under `TMPDIR` or a warning.

  (a) Header comment: after the sentence that ends `fails when the case's token-fail exists) and gh.`, add that the token stand-in writes the `XDG_CACHE_HOME` it got to the case's `token-cache`, and the gh stand-in appends the one it got to `gh-cache`, one line per call, each `unset` when the variable isn't set.

  (b) The `unset` line near the top: add `XDG_CACHE_HOME`, so a session's own value never reaches a case.

  (c) Token stand-in, as its first line: `echo "${XDG_CACHE_HOME-unset}" >"$STUB_DIR/token-cache"`. gh stand-in, after the line that writes `$STUB_DIR/token`: `echo "${XDG_CACHE_HOME-unset}" >>"$STUB_DIR/gh-cache"`.

  (d) `fresh`: also `mkdir -p "$case_dir/tmp"`, and set `home="$case_dir/home"`, `tmp="$case_dir/tmp"`, `xdg=unset`, `cwd=""`.

  (e) `run`: `HOME="$home"` in place of `HOME="$case_dir/home"`; `export TMPDIR="$tmp"`; `PATH="$case_dir/bin:$stubs:$outer_path"` (a case may put its own `stat` in `bin`; the directory needn't exist); `if [ "$xdg" = unset ]; then unset XDG_CACHE_HOME; else export XDG_CACHE_HOME="$xdg"; fi`; and `[ -z "$cwd" ] || cd "$cwd"`, all inside the subshell that already holds the exports. `run_unwritable`: add `TMPDIR="$case_dir/tmp"` to its `env` words, nothing else.

  (f) Helpers, beside `calls_are`: `gh_cache_is <value>` (the case's `gh-cache` exists, isn't empty, and every line equals the value), `token_cache_is <value>` (the one line of `token-cache`), `warned` (`says "gh-app: warning: gh's cache directory"`), and `uid="$(id -u)"`, `alt() { echo "$tmp/gh-app-cache-$uid"; }`.

  (g) Case (n), a new section between `(y)` and "everything else". Each state below is its own `fresh` (or `create_case` where it says so). "Unwritable home" means `: >"$case_dir/file"; home="$case_dir/file"`: a regular file where a directory should be, which no user can write into. No case may use a mode to make something unwritable, except the last. The last two are skipped for uid 0, each with a `skip` line; the one in `/` also uses stand-ins for `mktemp` and `mkdir`, so nothing is left there through them.

  | State | Run | Checks |
  |---|---|---|
  | home writable, `xdg=unset` | `issue view 5` | `exits 0`; `gh_cache_is unset`; `token_cache_is unset`; stderr empty; `$tmp` empty; `$home` empty (no `.cache` made, no probe left) |
  | `xdg="$case_dir/xdg"`, made empty; unwritable home | `issue view 5` | `gh_cache_is "$case_dir/xdg"`; that directory still empty; `$tmp` empty |
  | `xdg=""`, home writable | `issue view 5` | `gh_cache_is ""`; `$tmp` empty |
  | `xdg=rel`, `cwd="$case_dir"` | `issue view 5` | `gh_cache_is rel`; no `$case_dir/rel` made; `$tmp` empty |
  | unwritable home | `issue view 5` | `exits 0`; `gh_cache_is "$(alt)"`; `token_cache_is unset`; `[ "$(stat -c %a "$(alt)")" = 700 ]`; stderr empty; `$out` empty; `call_is "issue view 5"` |
  | the same case again, after `: >"$(alt)/kept"` | `issue view 5` | `gh_cache_is "$(alt)"`; `kept` still there |
  | `xdg="$case_dir/file/sub"` (under the file) | `issue view 5` | `gh_cache_is "$(alt)"`; `token_cache_is "$case_dir/file/sub"` |
  | `xdg=""`, unwritable home | `issue view 5` | `gh_cache_is "$(alt)"`; `token_cache_is ""` |
  | `xdg=file/sub`, `cwd="$case_dir"`, file made | `issue view 5` | `gh_cache_is "$(alt)"` (an absolute path) |
  | `create_case`, unwritable home | `pr create --title t --body b` | `exits 0`; `[ "$out" = "$url" ]`; `gh_cache_is "$(alt)"` (every call); `call_is "$auto_call"`; stderr empty |
  | unwritable home; `mkdir -m 755 "$(alt)"` | `issue view 5` | `exits 0`; `gh_cache_is unset`; `warned`; `says "$(alt)"`; `$out` empty; mode still 755; `calls_are 1` |
  | unwritable home; `mkdir -m 700 "$case_dir/real"`; `ln -s "$case_dir/real" "$(alt)"` | `issue view 5` | `gh_cache_is unset`; `warned`; `$case_dir/real` empty |
  | unwritable home; `: >"$(alt)"` | `issue view 5` | `gh_cache_is unset`; `warned`; `exits 0` |
  | unwritable home; `mkdir -m 700 "$(alt)"`; a `stat` stand-in in `$case_dir/bin` that prints `directory:$((uid + 1)):700` | `issue view 5` | `gh_cache_is unset`; `warned` |
  | unwritable home; `tmp="$case_dir/none/x"` | `issue view 5` | `gh_cache_is unset`; `warned`; `$case_dir/none` not made |
  | unwritable home; `tmp=rel`, `cwd="$case_dir"` | `issue view 5` | `gh_cache_is unset`; `warned`; no `$case_dir/rel` made |
  | unwritable home; `tmp="$case_dir/tmp/"` (a trailing slash) | `issue view 5` | `gh_cache_is "$case_dir/tmp/gh-app-cache-$uid"` |
  | unwritable home; `mkdir -m 755 "$(alt)"`; `rm "$case_dir/pr.json"` | `pr view 12` | `exits 1`; `says "no pull requests found"`; `warned`; `$out` empty |
  | unwritable home | `pr approve abc` | refused by its arguments; `$tmp` empty (nothing is made before the refusals) |
  | `home` is a dangling link | `issue view 5` | `gh_cache_is "$(alt)"` |
  | unwritable home; `tmp=rel`, made in `cwd="$case_dir"` | `issue view 5` | `gh_cache_is unset`; `warned`; `rel` empty |
  | unwritable home; `$(alt)` a file with mode 700 | `issue view 5` | `gh_cache_is unset`; `warned` |
  | unwritable home; `mkdir -m 700 "$(alt)"`; a `stat` stand-in that prints `directory:$uid:7000` | `issue view 5` | `gh_cache_is unset`; `warned` |
  | home writable; a `mktemp` stand-in that fails with a message | `issue view 5` | `gh_cache_is "$(alt)"`; stderr empty |
  | unwritable home; stderr closed, and again a FIFO whose only reader has been closed (no process to wait for); `$(alt)` with mode 755, and again with `tmp=rel` | `issue view 5` | `exits 0`; `call_is "issue view 5"`; `gh_cache_is unset` |
  | uid not 0 only, else `echo "skip (n) a missing directory in /: uid 0"`: `mkdir -m 700 "$(alt)"`; `xdg=/gh-app-test-no-such-dir`, `cwd="$case_dir"`; stand-ins for `mktemp` (records its template, fails) and `mkdir` (fails) | `issue view 5` | the template is `//.gh-app-probe.XXXXXX`; `gh_cache_is "$(alt)"`; nothing made in `/` |
  | uid not 0 only, else `echo "skip (n) a read-only cache: uid 0 ignores modes"`: home writable, `mkdir -p "$home/.cache/gh"`, `chmod 555 "$home/.cache/gh"` | `issue view 5` | `gh_cache_is "$(alt)"`; then `chmod 755` it back |

- [x] 1.2 `packages/gh-app.sh`: insert the block below directly after the line `export GH_TOKEN="$token"` and its comment, before the `pr approve` block. Change nothing in it. (The subshell and the `|| true` of each warning were added when the closed-stderr and reader-gone cases failed without them; the planning prototype didn't have them.) Verify: the tests end `0 failed`; `git diff packages/gh-app.sh` shows only this block and 1.3's comment.

  ```bash
  # gh keeps its cache (run logs, HTTP responses) in $XDG_CACHE_HOME/gh, or
  # ~/.cache/gh, which a sandboxed session can't write: `run view --log` then
  # fails after downloading the log (#177). When that directory can't be
  # written, gh gets a private one under TMPDIR. Set here, after the token is
  # minted, so gh-app-token keeps its installation cache where it was.

  # gh_cache_writable <dir>: whether a file can be made in the directory, or
  # in the nearest path above it that exists. Asked by making one: `[ -w ]`
  # can say yes where a sandbox then refuses the open. Leaves nothing behind.
  gh_cache_writable() {
    local dir="$1" probe
    while [[ ! -e "$dir" && ! -L "$dir" ]]; do
      case "$dir" in
        */*)
          dir="${dir%/*}"
          [[ -n "$dir" ]] || dir=/
          ;;
        *) dir=. ;;
      esac
    done
    [[ -d "$dir" ]] || return 1
    probe="$(mktemp -- "$dir/.gh-app-probe.XXXXXX" 2>/dev/null)" || return 1
    rm -f -- "$probe" 2>/dev/null || true
  }

  # gh_cache_fallback: exports XDG_CACHE_HOME for gh when its own cache can't
  # be written. Never fails and never writes to stdout: at worst gh runs as
  # it would have, after a warning.
  gh_cache_fallback() {
    local normal base dir info
    # As go-gh reads it: an empty value is unset, a relative one is used.
    if [[ -n "${XDG_CACHE_HOME:-}" ]]; then
      normal="$XDG_CACHE_HOME/gh"
    else
      normal="${HOME:-}/.cache/gh"
    fi
    if gh_cache_writable "$normal"; then
      return 0
    fi
    base="${TMPDIR:-/tmp}"
    while [[ "$base" == */ && "$base" != / ]]; do base="${base%/}"; done
    # gh's children run elsewhere: a relative cache would be a different
    # directory for each.
    if [[ "$base" != /* ]]; then
      # In a subshell, so SIGPIPE (a reader that has gone) ends only that.
      (echo "gh-app: warning: gh's cache directory $normal can't be written, and TMPDIR ($base) isn't an absolute path to put one under; gh runs with its cache as it is" >&2) || true
      return 0
    fi
    dir="${base%/}/gh-app-cache-$EUID"
    # Not -p: only this one directory is made, with its mode, in one step.
    mkdir -m 700 -- "$dir" 2>/dev/null || true
    # One lstat for type, owner and mode: gh replays what it finds here as
    # GitHub's, so the directory must be this user's and closed to others,
    # and was never open (a wrong mode is refused, not repaired).
    info="$(stat -c '%F:%u:%a' -- "$dir" 2>/dev/null)" || info=""
    if [[ "$info" =~ ^directory:$EUID:[0-7]?700$ ]]; then
      export XDG_CACHE_HOME="$dir"
      return 0
    fi
    (echo "gh-app: warning: gh's cache directory $normal can't be written, and $dir can't take its place: it must be a directory of yours with mode 700 (found: ${info:-nothing}); gh runs with its cache as it is" >&2) || true
  }
  gh_cache_fallback
  ```

  What each part protects. Don't reorder or loosen any of it:

  - **The call sits after `export GH_TOKEN`, never before `gh-app-token`.** Invariant: `gh-app-token` sees the caller's `XDG_CACHE_HOME`, so the installation cache stays in `~/.cache/coldlogic-ai`; and nothing is made on disk for a call the argument checks refuse.
  - **`gh_cache_writable` returns 0 before anything else is looked at.** Invariant: where gh's cache works today (a terminal, a hook, `coldlogic-prune-worktrees`), `XDG_CACHE_HOME` is untouched and no directory is made.
  - **`mktemp`, not `[ -w ]`.** Threat: a sandbox that answers `access` yes and `open` no; the override would then never happen where it is needed.
  - **`[[ ! -e "$dir" && ! -L "$dir" ]]` and `[[ -d "$dir" ]]`.** Invariant: the walk stops at a dangling link or a file and calls it unwritable, as gh's own `MkdirAll` would fail there; it can't loop (`/` and `.` exist).
  - **`mktemp`'s output is captured, and both commands' stderr dropped.** Invariant: nothing reaches stdout, which for `pr create` is the PR's URL alone.
  - **`mkdir -m 700` without `-p`, its failure ignored, then the check whatever happened.** Threat: a directory or link somebody else put at that name first. Invariant: the decision rests only on what `stat` finds afterwards; two calls racing to create it reach the same answer.
  - **One `stat -c '%F:%u:%a'`, no `-L`, matched whole against `directory:$EUID:[0-7]?700`.** Threat: a planted link or directory whose contents gh would replay as GitHub's log or API response, or a write through a link into another place. Invariant: used only when it is a real directory, owned by this user, with no access for group or others. A `stat` that fails or prints anything else refuses.
  - **No `chmod` to repair.** Threat: entries planted while it was open stay after the repair.
  - **`[[ "$base" != /* ]]` refuses.** Invariant: the exported path is absolute, so gh and each of its children mean the same directory.
  - **Every path through `gh_cache_fallback` returns 0, and the warning goes to `>&2`.** Invariant: this never changes `gh-app`'s exit code or stdout; gh's own result stands. Each `echo` is in a subshell that ends `|| true`: with stderr closed it fails, and with its reader gone it raises SIGPIPE, and either would end `gh-app` before gh ran.

- [x] 1.3 `packages/gh-app.sh`, header comment: before the paragraph that starts `# If the App's private key is not present`, add a paragraph saying that when gh's cache directory (`$XDG_CACHE_HOME/gh`, or `~/.cache/gh`) can't be written, as in a sandboxed session, gh runs with `XDG_CACHE_HOME` set to `${TMPDIR:-/tmp}/gh-app-cache-<uid>`, a directory of the user's with mode 0700, so `gh-app run view <id> --log` works there; that a directory there that is a link, another user's or open to others is not used, with a warning on stderr; and that `gh-app-token` keeps the caller's. Verify: read it back; it states nothing the block doesn't do.

- [x] 1.4 `packages/gh-app.nix`: add `pkgs.coreutils` to the wrapper's `runtimeInputs` (the list with `gh-app-token` and `pkgs.gh`), with a comment that `stat -c`, `mktemp` and `mkdir -m` must be GNU's on macOS too, where the caller's PATH has BSD's. The `tested` derivation doesn't change: it already has `coreutils`. Protects: on macOS a BSD `stat` would fail the check and no session would ever get the override. Verify: `devenv shell --quiet -- true` builds, which runs the tests inside the build.

- [x] 1.5 `README.md`, the `packages/gh-app.nix` row: before the sentence ``Its cases in `gh-app-test.sh` run when it builds.``, insert: ``When gh's cache directory (`$XDG_CACHE_HOME/gh`, or `~/.cache/gh`) can't be written, as in a sandboxed session, gh runs with `XDG_CACHE_HOME` set to `${TMPDIR:-/tmp}/gh-app-cache-<uid>`, so `gh-app run view <id> --log` works there without widening the sandbox; that directory is used only when it is a real directory of the user's with mode 0700, and otherwise `gh-app` warns on stderr and runs gh as it is. Elsewhere gh keeps its own cache.`` Keep the row on one line. Verify: the row is one line and reads back as written.

## 2. Checks

- [x] 2.1 Run `devenv shell --quiet -- openspec validate gh-app-sandbox-cache --strict`. Verify: it reports the change valid.
- [x] 2.2 Live, in the sandboxed session, with the branch's build: `devenv shell --quiet -- gh-app run view 46432918117 -R coldlogicsolutions/coldlogic-devenv --log` (redirect stdout to `"$TMPDIR/run.log"`; don't pipe it). It only reads. Verify: exit 0; the file holds the job's log lines; stderr has no `gh-app: warning`; `"$TMPDIR/gh-app-cache-$(id -u)"` has mode 700 and holds `gh/run-log-46432918117-*.zip`; nothing new is in `~/.cache/gh`. If the call is denied or asks for permission, report that; don't work around it.
- [x] 2.3 Run the gate on its own: `devenv shell --quiet -- scripts/check.sh` (to keep its output, redirect it to `"$TMPDIR/check.log"`; don't pipe it). Verify: it ends `check: all passed`. Its shell build runs `gh-app-test.sh`; its shellcheck step covers `packages/gh-app.sh` and `packages/gh-app-test.sh`, which the block has not been through.

## Workflow follow-up

- This change closes coldlogicsolutions/coldlogic-devenv#177 once merged.
- A live check on macOS, by hand in a sandboxed session there, since #177 was reported on macOS: the command of 2.2 for a run of that repository; then confirm that the probe was denied (the directory under `$TMPDIR` exists) and that `stat` is the wrapper's GNU one.
- The two open questions in design.md don't hold this change.
- Archive after review.
