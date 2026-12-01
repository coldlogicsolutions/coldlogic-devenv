# Design

## Context

See proposal.md for the motivation. What shapes the approach:

**Checked in this repository**

- devenv's `claude.code.hooks` (src/modules/integrations/claude.nix at the locked revision `8566ba5`) gives a hook only `enable`, `name`, `hookType`, `matcher` and `command`, and its `hookType` enum has no `UserPromptExpansion`. It emits `{ matcher; hooks = [ { type = "command"; command; } ]; }` and nothing else, so `async` can't be set through it.
- The settings are one `files."${config.claude.code.settingsPath}".json` value that several modules define, and its lists concatenate: `profiles/rust-lib/devenv.nix` adds to `sandbox.filesystem.allowWrite` and `network.allowedDomains` that way, and `devenv.nix` says so where it defines them.
- The sandbox's `allowWrite` in `devenv.nix` holds `~/.cache/nix`, `~/.cache/devenv`, `~/.local/share/devenv`, `~/.cache/prek`, `~/.npm`, the gpg home and the sibling worktrees. `~/.local/state` is not in it.
- `gh-app pr create` prints the new PR's URL, and only that, on stdout (`packages/gh-app.sh`), and exits 1 with the PR open when auto-merge couldn't be turned on.
- The existing hooks: the guard is `PreToolUse` on `Bash|Read|Edit|Write|MultiEdit|NotebookEdit|Grep|Glob`; prune-worktrees is on `SessionStart` and `Stop`; session-env and memory-recall on `SessionStart`; devenv's own `git-hooks-run` on `PostToolUse` for `Edit|MultiEdit|Write`. None matches `Agent` or `Skill`.
- Build-time tests run the raw script under `bash` with stand-ins written by the test with the test's own `bash` as the interpreter (`write_exe` in `packages/session-env-test.sh`, the `curl` stub in `packages/memory-recall-test.sh`). `scripts/check.sh` names the packages whose tests the shell build runs only in a comment; the gate spec's requirement names none.
- A harness worktree starts on a branch named `worktree-agent-<hex>`.

**Checked against code.claude.com/docs/en/hooks, hooks-guide and permissions (2026-12-01)**

- Events used: `SessionStart` (sources `startup`, `resume`, `clear`, `compact`, `fork`), `SessionEnd` (reasons `clear`, `resume`, `logout`, `prompt_input_exit`, `other`; a 1.5-second budget), `PreToolUse`, `PostToolUse` (after a tool succeeds; a failed command goes to `PostToolUseFailure`), `UserPromptExpansion`, `Stop`.
- Every event's input has `session_id`, `cwd`, `hook_event_name`; inside a subagent or in-process teammate it also has `agent_id` and `agent_type`. Settings hooks run inside subagents.
- `tool_input` for Bash: `command`, `description`, `timeout`, `run_in_background`. For Agent: `prompt`, `description`, `subagent_type`, `model`. Bash's `tool_response` has `stdout`, `stderr`, `interrupted`.
- `UserPromptExpansion` "runs when a user-typed command expands into a prompt", with `command_name`, `command_args`, `command_source`, `expansion_type`, and its matcher is the command name. The page says a `PreToolUse` hook on `Skill` fires only when Claude calls the tool, and typing `/skillname` bypasses it.
- `async: true` starts the hook and continues at once; its `timeout` is not enforced; its stdout is read for a JSON response whose `additionalContext` reaches the model on the next turn, so a silent hook must print nothing. In `-p` mode a running async hook is killed at teardown.
- A command without `args` is run by `sh -c`; hooks inherit Claude Code's environment (so `REX_BLOCK` and `PATH`) and get `CLAUDE_PROJECT_DIR`. An event's matching hooks run in parallel.
- The per-handler `if` field takes one permission rule and works on `PreToolUse` and `PostToolUse`. Bash rules strip `timeout`, `time`, `nice`, `nohup`, `stdbuf`, `command`, `builtin`, `noglob` and bare `xargs` only: the permissions page names environment runners as not stripped, and `Bash(git push *)` as not matching `git -C . push`. No minimum version is given for `if`.

**Checked against rex 0.1.0-preview.25 (help output, one `whoami --json`, one `session inspect --json`)**

- `rex whoami --json` has `session_id` (`session:<uuid>`), `window_id` (`window:<uuid>`) and `block_id` (`block:<uuid>`), beside host, account and tailnet fields this design never stores.
- `rex session inspect <id> --json` has the session's `label` and, for each window, `window_id`, `label` and the `block_id`s in it. Nothing in it says whether a label is generated.
- `rex window rename [WINDOW] LABEL` and `rex session rename [SESSION] LABEL`; `--autostart` and `--timeout DURATION` are global options.
- The sample tab's default label, `Window e1c63c2c`, is `Window ` and the last eight characters of its window ID.

**Assumed, each covered by a live check in tasks.md**

- The Agent tool's input has a `name` field, and the Skill tool's has `skill` and `args`. Neither is in the hooks page's tables. A missing field means no number, or no review label, never an error.
- `--` ends `rex`'s options. Its help has the layout of a Go flag parser that does, but renaming anything to find out was out of bounds for this plan.
- Rex's generated session labels are two lower-case words joined by `-` (one sample: `gentle-marsh`).
- A hook's `$PPID` is the Claude Code process, because `sh -c` with one simple command replaces itself with it.
- The installed Claude Code loads settings with `UserPromptExpansion` and `async` (the program of 2.1.325 lists `UserPromptExpansion` with `command_name` and `command_args`; how it loads the settings wasn't read), and an older one ignores a hook event it doesn't know rather than rejecting the settings file.

**Checked while implementing**

- `gh pr view` without `--json`, not on a terminal, prints a header with a line `state:<tab>MERGED`, then `--` and the PR's body (one real run). Only the header is read. The `--json state` shape is gh's documented one and wasn't run.
- The hooks and tools pages still have no `name` for the Agent tool ("a call that carries a `name` can launch a teammate instead" is the only mention) and no input table for Skill. The fields are read as optional strings.
- A matcher with a character outside letters, digits, `_`, `-`, spaces, `,` and `|` is an unanchored JavaScript regular expression, so `^code-review(:code-review)?$` is one, and `Agent`, `Skill` and `Bash` are exact.
- An unknown hook event is documented only as a warning in one example (`Unknown hook event "..." was ignored`, 2.1.331), not as a rule. Live check 0 stands.
- `session inspect` has a window's blocks at `.windows[].layers[].blocks[].block_id` (one sample, with one layer). Several layers, and a layer without `blocks`, are untested against Rex; the stand-in has both. `.layout` names blocks too and isn't read.

## Goals / Non-Goals

**Goals:**

- The two names are right most of the time with nothing asked of the model, and wrong only by being stale.
- A user's own name is never replaced, including one given before the session started.
- No tool call, prompt or session start waits on Rex.
- Guardrails against the easy mistakes: renaming another tab, a label that is an option or carries control characters, a hook that prints into the context, a second session fighting over the tab.

**Non-Goals:**

- A security boundary. The hook runs as the user, outside the sandbox, on text the session wrote; it limits what that text can become (a short label on the session's own tab), not what a hostile local process could do.
- Knowing a PR's real state. No hook contacts GitHub.
- Naming panes, or sessions outside Rex.
- Following a pane the user moves to another tab mid-session.
- The Claude session's title.

## Decisions

### 1. Hooks written into the settings' `hooks` key, not through `claude.code.hooks`

Seven entries, all `type = "command"` in shell form, each the package's store path and one fixed word:

| Event | Matcher | Word | `async` |
| :- | :- | :- | :- |
| `SessionStart` | none | `session-start` | true |
| `SessionEnd` | none | `session-end` | no |
| `PreToolUse` | `Agent` | `agent` | true |
| `PreToolUse` | `Skill` | `skill` | true |
| `UserPromptExpansion` | `^code-review(:code-review)?$` | `expansion` | true |
| `PostToolUse` | `Bash` | `bash` | true |
| `Stop` | none | `stop` | true |

`PreToolUse` for Agent and Skill because the stage starts when the agent or review starts; `PostToolUse` on Agent fires when a foreground agent returns, minutes later. `PostToolUse` for Bash because only a command that succeeded counts and the PR number is in its output. The word is a constant from Nix, so the command line holds nothing from input.

`SessionEnd` is not `async`: the session is exiting and a background process may be killed. It only edits state files, with no `rex` or `git`, inside the 1.5-second budget.

*Rejected: `claude.code.hooks`.* It can't set `async` or name `UserPromptExpansion`. The synchronous form that detaches itself, as prune-worktrees does, still makes every Bash call wait for a process to start and read its input.

*Rejected: `if` filters for Bash.* In these projects nearly every command is `devenv shell --quiet -- ...`, which `Bash(git switch *)` doesn't match, and neither does `git -C dir switch`. Matching would need a handler per spelling (`Bash(devenv shell *)` among them, which is almost every call), and still spawn. One handler with an early exit in the script is simpler: without `REX_BLOCK` it exits before reading stdin; inside Rex it reads stdin and leaves on a builtin substring test unless the input holds `git` with `switch` or `checkout`, or `gh-app`.

*Rejected: `UserPromptSubmit` for the typed command.* It runs on every prompt and the docs don't say it sees a slash command before expansion; `UserPromptExpansion` is the documented path and matches on the command name.

*Rejected: `args` (exec form).* The script takes one fixed word; shell form of a store path and a constant is as safe, and exec form's minimum version isn't documented.

### 2. Seeing a command through wrappers: read the text, take the name from it

The branch name is in the command text however the command is wrapped, so the hook doesn't need to know which directory `git` ran in. Two bash regular expressions over `tool_input.command`, each anchored so the word isn't the tail of another (`[^A-Za-z0-9_./-]` or the start before it):

- branch: `git`, any number of ` -C <word>`, `switch` or `checkout`, optional other words with no `;`, `&` or `|`, then `-c`, `-C`, `-b`, `-B`, `--create` or `--force-create` (a cluster ending in `c` or `b`, such as `-fc`, too), then the name, optionally in one pair of quotes. The name must match `^[A-Za-z0-9._/-]+$` after the quotes are removed, or the event is ignored.
- PR: `gh-app`, optional words, `pr`, `create` or `new`; or `pr view`.

This covers `devenv shell --quiet -- git switch ...`, `git -C dir switch ...`, `env -C dir git ...` and `cd dir && git ...` alike. It also matches the text inside an `echo` or a commit message. That costs a wrong topic until the next event, and is accepted: the guard's full parser is not worth reusing for a label.

### 3. Labels

`<Stage>` or `<Stage> <topic>`; `PR #<n> waiting`; `PRs #<a> #<b> #<c> +<k> waiting`. Stage words are constants. The topic is a number (digits the hook matched) or a branch's name after its first `/`, with every character outside `[A-Za-z0-9._-]` turned into `-`, leading `-` and `.` removed, cut to 24. Labels are ASCII, so bytes, characters and code points are the same count and `LC_ALL=C` slicing is exact; the cap is 40. With neither a number nor a usable branch, the label is the stage word alone.

Agent descriptions, prompts and PR titles are not used: they are free text the model or a contributor wrote, and a number or a branch name says enough. Of an agent's `name`, only trailing digits are taken.

Where the topic comes from, per event:

- Agent start: digits at the end of `tool_input.name`, else the branch of the event's `cwd` (`git symbolic-ref --short -q HEAD`, 2-second limit, `GIT_OPTIONAL_LOCKS=0`), unless that is `main`, `master` or `worktree-*`.
- Review: a number in the arguments (`#?<digits>` as a whole word, or `/pull/<digits>`), without the value of `--max-findings`, else the branch as above.
- Branch creation: the name in the command. The stage is the running subagent's (`agent_type` of the event) when it is one of the five, else `Coding`: a planner that creates its change's branch shows `Planning rex-names`, the main session or a coder shows `Coding rex-names`.

The Rex session's label is the base name of the directory holding the git common dir of `CLAUDE_PROJECT_DIR` (else `cwd`), when that dir is named `.git`; cleaned the same way, cut to 40.

### 4. PRs waiting

The window's state holds a list of PR numbers (at most 8, no duplicates). `pr create` appends and shows the list. Research, Planning, Coding and a new branch clear it: the latest work wins, as the user settled. Reviewing keeps it, because in this module's flow the PR is opened first and reviewed after; the `Stop` hook then puts `PR #n waiting` back when the reviewing turn ends. `Stop` does nothing else, and nothing when the list is empty.

A PR leaves the list when a successful `gh-app pr view` prints `"state":"MERGED"` or `"CLOSED"`, or a line `state:` then that word. The number is the one in the command, else the only one in the list; otherwise nothing changes.

What stays stale: a PR merged or closed without the session viewing it stays `waiting` until new work starts. A `pr create` that exits non-zero with the PR open (auto-merge refused) is not recorded, since `PostToolUse` doesn't run. Both are stated in the README.

*Cut:* reading `gh-app pr checks` and `pr merge` output; a `PostToolUseFailure` hook for the refused auto-merge; polling GitHub.

### 5. Whose name is it: default or ours, read fresh

Rex doesn't say whether a label is generated, so "first seen" can't be trusted: the first label a session sees may be one the user typed an hour earlier. Instead the hook recognises the two defaults by shape and its own labels by an exact record:

- tab: rename only when the current label is `Window <last 8 of the window ID>`, or equals the `label` recorded for that window;
- Rex session: rename only when the current label equals the `label` recorded for that session, or, while nothing is recorded for it, matches `^[a-z]+-[a-z]+$`.

The current label comes from `rex session inspect` in the same run, just before the rename. The window's default is exact. The session's is a pattern: a user's own two-word lower-case name (`side-quest`) would be taken for generated (see Open Questions). The pattern is tried only before the hooks have ever named that Rex session, so a user who renames it back keeps their name from then on.

*Rejected: recognising our labels by their shape* (`Coding ...`), without a record. It needs no state for the comparison, but a user who names a tab `Coding the parser` would lose it.

*Rejected: "the label first seen is the default".* It takes exactly the names the user chose before the session started.

### 6. Claims: first session to start, until it ends

One state file per Rex window and one per Rex session, in `${XDG_STATE_HOME:-$HOME/.local/state}/coldlogic/rex` (0700):

- `window-<uuid>.json`: `owner` (Claude `session_id`), `pid`, `label` (last set), `stage`, `topic`, `prs`.
- `session-<uuid>.json`: `owner`, `pid`, `label`.

Only `session-start` claims: the window's file first, then, once `git` has given the project a name, the Rex session's. With no name (outside a checkout, nothing left after cleaning, `git` too slow or past the 8 seconds) the Rex session isn't claimed, so a session that can't name it keeps no other from doing so. The window's claim waits on no `git`. A file is free when it has no `owner`, when `owner` is this session, or when `pid` is recorded and `kill -0` fails. Claiming a window from another owner (whose pid is gone) resets `stage`, `topic` and `prs` and keeps `label`, so the new session can replace the old one's label. So does claiming a file with no owner when the event's `source` is `startup` or `fork`: the session that ended left its PRs there, and a new one's first `Stop` would show them as its own. `clear`, `resume`, `compact` and a missing or unknown source keep them, since the work goes on. The owner tests come first, so a session with source `startup` or `fork` never claims while the owner lives. One exception to a live owner: with source `clear` or `resume`, a recorded pid equal to this run's counts as the same owner, claimed with its work kept. Its `SessionEnd` was cut off or lost the lock, and the next session in the same process would otherwise be locked out until Claude Code exits. Every other event acts only when `owner` equals its `session_id`. `session-end` removes `owner` and `pid` from every file this session owns.

This one rule answers the cases:

- **Subagents and in-process teammates**: same `session_id`, so their events count. Which repository a subagent works in doesn't matter: the tab is found from `REX_BLOCK`, not from `cwd`, and no state is kept per repository.
- **A background fork, a headless `claude -p` the session started, a teammate in its own process**: a different `session_id` with the same `REX_BLOCK`. It starts while the owner lives, gets no claim, and renames nothing.
- **A second pane in the tab**: the first session keeps the tab (the issue asked which: the first to start).
- **Two projects in one Rex session**: the first names the Rex session; each still owns its own tab.
- **`/clear` and `/resume`**: `SessionEnd` frees, the following `SessionStart` claims.
- **A crash**: the pid is gone, so the next session start claims.
- **A cron or headless session outside Rex**: no `REX_BLOCK`, nothing runs. One typed into a Rex tab by hand, with no other session there, claims and names like any other; that is accepted.

`pid` is `$PPID`, recorded only when greater than 1. If the assumption about `$PPID` is wrong the pid looks dead at once and a later session can take a tab from a living one at its start; live check 6 would show it.

*Rejected: claiming lazily on any event.* A background fork that outlives its parent would take the tab on its next command.

*Rejected: a time-based lease.* It needs a write on every event to stay fresh, and a quiet session would lose its tab.

### 7. Concurrency and pruning

Hooks of one event run in parallel, and three Agent calls in one message start three. Without ordering, the tab could end as one label and the record as another, and since a tab is renamed only when its label equals the record, that would lock the hooks out of the tab for good. So every run that reads or writes state holds one lock, `lock/` in the state directory, made with `mkdir`: up to 20 tries 0.1 s apart (10 for `session-end`), a lock older than 30 seconds removed once and retried, and on failure the run exits. The lock is held across inspect, rename and the state write. State is written after the rename succeeds, through `mktemp` in the same directory and `mv -f`; a failed write leaves a tab the hooks no longer rename, which is the safe direction.

`session-start` removes `window-*.json` and `session-*.json` files in the directory older than 30 days (`find -maxdepth 1 -type f -mtime +30`). A tab untouched that long loses its record and its label counts as the user's.

### 8. Target and safety

Order of a run, each step ending the run silently on failure:

1. `COLDLOGIC_REX_NAMES` is not `0`; `REX_BLOCK` matches `^block:[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$`; `HOME` is set.
2. Read stdin (2-second limit); for `bash`, the substring test; `jq` for the fields; work out what the event means. No meaning, no `rex` call.
3. `rex` is on `PATH`. `rex --autostart=false --timeout 2s whoami --json`: `block_id` equals `REX_BLOCK`, and `session_id` and `window_id` have their shapes.
4. Lock; read state; check the claim.
5. `rex --autostart=false --timeout 2s session inspect <session_id> --json`: the window is listed and holds the block; read the labels.
6. `rex --autostart=false --timeout 2s window rename -- <window_id> <label>` (or `session rename -- <session_id> <label>`), then write state.

Invariants:

- **Never another tab.** The target IDs come from `whoami`, are checked against `REX_BLOCK` and against the inspect output, and are full IDs. Nothing from the hook's input is ever a target.
- **Never another command.** The script holds exactly four `rex` invocations, all with `--autostart=false` so a hook never starts a server. The test's stand-in fails on any other subcommand.
- **Never a shell over input.** Arguments are separate quoted words; no `eval`, no `sh -c`, no `xargs`. State is written with `jq -n --arg`, never by pasting strings.
- **Never an option.** Labels start with a stage word or `PR`, session names with a letter or digit after cleaning, IDs with `window:` or `session:`. `--` is passed as well; if live check 1 shows `rex` rejects it, it is dropped and the construction still holds.
- **Never output.** `exec >/dev/null 2>&1` first, `trap 'exit 0' EXIT`, no `errexit`.
- **Never long.** Every `rex` call runs under `timeout -k 1 3` and every `git` call under `timeout -k 1 2`; none starts once `SECONDS` passes 8. The worst case is about 12 seconds, in the background.
- **Nothing private kept.** `whoami`'s host, account and tailnet fields are read by `jq` and dropped; state holds IDs, a pid and labels. There is no log.

Version drift: a field that is missing or has another shape fails a check above and ends the run. The hook does not look at `rex version`.

### 9. One package, wired in the developer profile only

`packages/rex-names.nix` builds `coldlogic-rex-names` with `writeShellApplication`, `runtimeInputs` coreutils, findutils, git and jq, and `bashOptions = [ ]`, as session-env does. `rex` is not an input: it is the user's, found on the `PATH` the hook inherits. Nothing GNU-only is used outside those inputs, so it behaves the same on macOS.

`packages/rex-names-test.sh` runs the raw script at build with a `rex` stand-in the test writes (interpreter: the test's own `bash`). The stand-in appends each invocation's arguments to a log, answers `whoami` and `session inspect` from fixture files, applies a rename to the fixture so sequences can be followed, and has modes to fail, hang and print nonsense. Test-only inputs: `XDG_STATE_HOME` for the state directory, `COLDLOGIC_REX_NAMES_PID`, which replaces `$PPID`, and `COLDLOGIC_REX_NAMES_EXPLAIN`, a file that receives what an event was read as, after which the run stops before any `rex` call.

In `devenv.nix`, inside `profiles.developer.module`: the package in `packages` (so the shell build always runs its tests), the seven entries under `files."${config.claude.code.settingsPath}".json.hooks`, and `rexNamesSettingsCheck`, a string that is `""` or fails evaluation, spliced into `coldlogic:generated-files-stale` beside `runtimeDirSettingsCheck`. It reads the merged settings and asserts that every handler whose command holds `coldlogic-rex-names` has `async == true`, except the one ending in `session-end`, and that there are seven.

Interactions:

- **Guard**: it matches neither `Agent` nor `Skill`, and an async hook can't decide a tool call. No permission changes.
- **prek and git hooks**: untouched; the hook makes no commit and writes nothing in a checkout.
- **Other SessionStart and Stop hooks**: independent processes, run in parallel; this one prints nothing, so memory-recall's context is unchanged.
- **A project's own hooks**: lists concatenate, so they stay. A project or user turns this off with `COLDLOGIC_REX_NAMES=0` in the environment Claude Code starts in.
- **`rex skill setup --session-naming`**: must stay off, or the agent and the hook both name the Rex session. The README says so.

## Risks / Trade-offs

- [An older Claude Code rejects the settings because of `UserPromptExpansion` or `async`, and loses the guard with them] → Live check 0 starts a session and confirms the guard still denies `git push --force`. If it doesn't, remove the `UserPromptExpansion` entry; the typed `/code-review` then sets no label, and nothing else changes. The README names the Claude Code version the checks passed on.
- [`rex` changes its JSON or its commands] → Every field is shape-checked and a mismatch is silence. The cost is that naming stops without a message; the README's troubleshooting line says to run `rex --autostart=false whoami --json` and compare.
- [A user's two-word lower-case session name is taken for a generated one] → Only at session start, and only once per Rex session: after the hooks have named it, the pattern is no longer tried, so renaming it back sticks. Open question 1.
- [A stale claim: the owner's pid was reused by another of the user's processes] → The tab is simply not renamed by later sessions until the 30-day prune or until the state file is removed. Safe direction; README notes the directory.
- [A wrong topic from command text that only mentions `git switch -c`] → Replaced by the next event. Not worth a parser.
- [A process per Bash call] → Outside Rex it exits on its first test. Inside Rex it reads stdin and exits on a builtin match for most commands. It is async, so the cost is CPU, not waiting.
- [Hook failures are invisible] → By design. `claude --debug` shows hook runs; there is no log to grow or leak names.
- [`Stop` flips `Reviewing` back to `PR waiting` while a background review still runs] → The label is still true. Open question 2 lets the user drop the `Stop` hook.
- [The lock is held while `rex` is called] → At most about 9 seconds, by background processes only; a waiter gives up after 2 seconds and its event is lost, which leaves a label one event old.
- [A pane moved to another tab keeps naming nothing until its next session start] → Accepted; non-goal.

## Migration Plan

Merge, then `devenv update coldlogic-devenv` in a project and restart its sessions, since hooks are read at start. Existing tab and session names are untouched unless they are Rex's defaults. Rollback: revert the commit; the state directory can be deleted at any time and nothing else is left behind.

## Open Questions

None. Decided, each with the recommended answer:

1. The Rex session's default is recognised by the pattern two lower-case words joined by `-`, tried until the hooks first name that Rex session.
2. The tab returns to `PR #n waiting` when the turn that reviewed ends (the `Stop` hook).
3. If the installed Claude Code rejects `UserPromptExpansion` (live check 0), its entry is dropped and the typed `/code-review` sets no label.
4. A headless run typed by hand in a tab no session holds counts as a session.

Rex isn't asked for a field that says a label is generated; nothing here waits on one.
