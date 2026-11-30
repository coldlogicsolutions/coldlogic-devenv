# Design

## Context

See proposal.md for why. What shapes the approach:

- `packages/gh-app.sh` has no handling of `pr create`: the words fall through to `exec gh "$@"` on the last line. The `pr merge` block already holds every check auto-merge needs: the App's own PR, not a draft, the base branch's rules requiring an approval that a push dismisses (fails closed), and the head commit pinned with `--match-head-commit`.
- The script's rule, in its own comment and in the `gh-app` spec ("Options go after the subcommand"), is that a refusal by the arguments alone comes before the key is read. `pr review` already reads its words the way gh's flag parser (pflag) does, with `pflag_true` and `review_words`.
- `gh-app` runs under `errexit`, `nounset` and `pipefail` (writeShellApplication), and its tests run inside the package build with stand-ins for `gh` and `gh-app-token`.
- The guard (`packages/claude-guard.py`) leaves `gh-app pr create` to the rules, and asks when a create gives no body, since gh would prompt. The module allows `gh-app pr create *` and `gh-app pr merge *`.

### Checked, and how

Read in this repository: everything above; `packages/gh-app-test.sh` and its stand-in; the guard's `gh-app` branch and its tests for `gh-app pr create`; `devenv.nix`'s allow list; the specs named in the proposal.

Run in the developer shell: `gh --version` is 2.104.0, and `gh pr create --help` lists the options this design reads. It has `--attach`, a value-taking option the findings didn't list, and says of it: "If some attachments upload and others fail, the pull request is still created ... The command then exits with a non-zero status, but the new pull request's URL is still printed to stdout."

Read from gh's source at tag v2.104.0 (`pkg/cmd/pr/create/create.go`, `pkg/cmd/pr/merge/merge.go`), through a fetch tool that quotes and summarises, so second-hand:

- `gh pr merge --auto` doesn't always enable auto-merge. `autoMerge` is `opts.AutoMergeEnable && !isImmediatelyMergeable(pr.MergeStateStatus)`, and a status of clean, has-hooks or unstable counts as immediately mergeable: such a PR is merged at once. This confirms the findings' claim, and adds that failing checks ("unstable") don't hold it back.
- `gh pr create` prints the URL whenever the PR exists (`if pr != nil { fmt.Fprintln(opts.IO.Out, pr.URL) }`) and then returns the error of the step that failed after it ("pull request update failed"). This confirms that gh can fail having printed a URL.
- Before creating, gh looks for an open PR for the same head and base and fails with `a pull request for branch ... already exists`. This confirms that running create again makes no second PR.
- Without a terminal to prompt on, gh fails unless it has a title and a body or a fill option. `--dry-run` writes "Would have created a Pull Request with:" and the details to stdout. `--web` returns before any of this and prints no PR URL.

Built and run while planning: a reference script and its tests, the starting point of `packages/gh-app.sh` and `packages/gh-app-test.sh`. The tests passed against it, 1054 of 1054, and the 421 cases of before the change passed unchanged, so the `pr merge` refactor changes no tested behaviour. The gate (`scripts/check.sh`) was run with the planning files and that reference in place and nothing else changed: `check: all passed`, with `guard tests` at `2266/2266`.

After implementation, decisions 12 to 14 included, `packages/gh-app-test.sh` passes 1392 of 1392.

### Assumed, not checked

- How pflag reads a cluster and `=` (below, "Reading the words"). This follows `review_words`, whose cases were checked against gh when it was written, and my reading of pflag; no gh was run with these spellings here.
- That GitHub reports a PR whose required approval is missing as blocked, so that gh enables auto-merge rather than merging. This is what `gh-app pr merge --auto` relies on today.
- That turning auto-merge on for a PR that already has it succeeds.
- That `gh pr create` writes nothing but the URL to stdout when stdout isn't a terminal.
- That gh refuses `--editor` and `--recover` when it can't prompt.
- `gh pr merge --help` could not be run here: the guard denies `gh pr merge` in any form. The merge options used are the ones the script already passes.

The live checks in tasks.md cover each of these.

## Goals / Non-Goals

**Goals:**

- One command opens a session's PR the way the conventions require, with no step to remember.
- Auto-merge from `pr create` passes exactly the checks `pr merge --auto` makes, from the same code.
- When part of it fails, the session is told what state the PR is in and the one command that finishes the job.
- The words are read as gh reads them, so an option's value is never taken for an option (#120 and #121 are that fault in the guard).

**Non-Goals:**

- Making create idempotent, or finding an existing PR for the branch.
- A flag to skip the reviewer or auto-merge.
- Changing what the guard decides, or the allow list.
- Fixing #120 or #121, or changing how `pr merge` reads its own words.
- Checking the head commit's shape in `pr merge`. Today it passes whatever `gh pr view` gave to `--match-head-commit`; that stays as it is.

## Decisions

### 1. Create, then read the PR from the URL gh printed

`gh-app pr create` runs `gh pr create` with its stdout captured, prints what it captured, and takes the repository and number from it with the URL pattern `pr approve` already uses. Nothing about `-R`, `GH_REPO`, the remote or the branch is parsed.

Alternatives rejected:

- **Work out the PR from the arguments** (`-R`, `-H`, `GH_REPO`, the current branch) and look it up with `gh pr view`. It repeats gh's own resolution, with its fork and remote rules, and any difference turns auto-merge on for the wrong PR.
- **Create through `gh api`**, which returns JSON. It would drop `--fill`, `--template`, `--attach`, labels, projects and gh's push check, and sessions would have a second syntax to learn.
- **A guard rule that denies `gh-app pr create` without `--reviewer`**, from the issue. It polices the step instead of removing it, and does nothing for auto-merge.

All of stdout must be one PR URL. gh's source prints only the URL there, and a dry run's text can hold a URL on a line of its own (a body that mentions another PR), which must not be taken for the new PR. Bash's `=~` anchors `^` and `$` to the whole string, so a second line fails the match. A looser "last line that looks like a URL" rule was rejected for that reason.

### 2. The checks are shared with `pr merge`, as two functions

The `pr merge` block's read of the PR with its author and draft checks becomes `own_ready_pr`, and its ruleset check becomes `approval_rule`. Each returns 1 with its reason on stderr and never exits, so `pr create` can add what to do next. `pr merge` calls them with `|| exit 1`, which is what it did inline. The messages are unchanged.

`pr create` then runs `gh pr merge <number> --repo <slug> --auto --squash --match-head-commit <head>` itself.

Alternatives rejected:

- **Re-run the script** (`gh-app pr merge ...` from inside `gh-app`). It mints a second token and depends on `gh-app` being on PATH under its own name, which the tests' direct run of the script doesn't give.
- **One function that also execs the merge.** `pr merge` must pass the session's own words to gh (`exec gh "$@" --match-head-commit`), and `pr create` must not exit inside it.
- **Copy the checks into the create block.** Two copies of a security check drift.

The ruleset check must come before `gh pr merge --auto` because gh merges a mergeable PR at once (Context). It is inside the shared path, so `pr create` can't reach the merge without it.

### 3. The reviewer goes before the session's words

`gh pr <sub> --reviewer <approver> <the session's words>`. After them, a `--` among the words would turn `--reviewer` into two arguments and gh would refuse the call. As its own argv word after `--reviewer`, the approver's name is only ever a value, whatever `GH_APP_APPROVER` holds.

A reviewer option with an empty value (`--reviewer=`, `-r ""`) doesn't count as a reviewer given: the approver is added. Decision 1 of the settled list says the default is added "only when no reviewer is given", and an empty one names nobody.

### 4. Reading the words

`create_words` reads the words once and sets five variables: the word that asked for a draft, for `--web`, for help, and for a dry run (empty when none, the last occurrence winning), and whether a reviewer was given. It follows pflag:

- `--` ends the options.
- `--name=value` is one word. `--name` for a value-taking option takes the next word, whatever it looks like. The value-taking long options are `--assignee --attach --base --body --body-file --head --label --milestone --project --recover --repo --reviewer --template --title`.
- A boolean long option is on when bare, and with `=value` only for a value pflag reads as true (`1 t T true TRUE True`). Anything else, which pflag reads as false or rejects, is off.
- A cluster is read letter by letter. `d e f h w` are boolean; `=` and at least one more character after a boolean letter are its value and end the cluster (`-fd=false`). `a B b F H l m p R r T t` take a value: the rest of the word, past an `=` when more follows it, or the next word when the letter is last. Any other letter ends the reading, since gh refuses the call.

Setting variables instead of printing a result, as `review_words` does, avoids a subshell and parsing a line back; the function is called once.

Alternative rejected: **scan for the words `--draft` and `-d` anywhere.** That is the fault of #121: `--title -d` and `--body "--draft is off"` would be refused, and `-fd` missed.

Where this reading and gh's could differ, each direction is safe:

| The reading says | gh says | What happens |
| --- | --- | --- |
| no draft | a draft | gh opens a draft; `own_ready_pr` refuses it, so no auto-merge, and the command exits 1 saying so |
| a draft or `--web` | neither | refused; nothing is created |
| help | not help | gh gets `pr create --help` only, so nothing is created |
| not help | help | run as the App; gh prints help, exits 0 with no URL, and the command exits 1 saying no URL was printed |
| a reviewer | none | no reviewer is asked; the PR is otherwise right |
| no reviewer | one | the approver is asked as well |
| a dry run | a real create | all of stdout is the PR's URL, so auto-merge is turned on anyway |
| no dry run | a dry run | gh exits 0 with no URL; the command exits 1 saying so |

### 5. Draft and `--web` are refused first, even with help or a dry run

Both are refused by the arguments, before the key is read, as `pr review --approve` is. `--web` creates nothing through the App: the browser opens the form as whoever is signed in there, and gh prints no URL. A draft can't have auto-merge and isn't ready for review.

Refusing them ahead of help mirrors `pr review`, which refuses `--help --approve`, and keeps one order: refuse, then help, then the key.

### 6. Help runs `gh pr create --help` and nothing else

On the help path gh runs before the token is exported, so it has no App token and would fall back to whatever credentials `gh` finds, the user's own. If the session's words were passed, as `pr review`'s help path passes them, a word this reading takes for help and gh doesn't would create the PR as the user. So gh gets the fixed words `pr <create|new> --help`, and none of the session's.

Alternative rejected: **mint the token first and pass the words.** Help would then need the key, and `gh-app pr create --help` is allowed by the guard as a command that waits for nobody.

### 7. A dry run is a create that prints no URL

There is no separate path. gh gets the reviewer too, so what it prints is what the real create would send. Afterwards: all of stdout a PR URL means a PR exists and gets auto-merge; otherwise gh's exit code is the command's. The dry-run flag is read only to tell "gh succeeded and printed no URL" apart: expected in a dry run, an error otherwise.

### 8. Outcomes and exit codes

| gh's exit | stdout is one PR URL | Auto-merge | Exit | stderr |
| --- | --- | --- | --- | --- |
| 0 | yes | turned on | 0 | nothing of gh-app's |
| 0 | yes | not turned on | 1 | the reason; the PR is open, don't create it again; and, unless a check refused (decision 14), `run: gh-app pr merge <n> -R <slug> --auto --squash` |
| not 0 | yes | turned on | gh's | the PR is open with auto-merge on, gh failed, don't create it again |
| not 0 | yes | not turned on | 1 | as the second row |
| not 0 | no | not tried | gh's | gh's own message only |
| 0 | no, dry run | not tried | 0 | nothing |
| 0 | no | not tried | 1 | no URL was printed; auto-merge was not turned on |

stdout is always exactly what `gh pr create` printed, unless it can't be written; then an exit of 0 in the table is 1 (decision 12). `gh pr merge`'s own output is sent to stderr, so a caller that captures stdout gets the URL alone.

gh failing after it printed a URL still gets auto-merge: the PR exists, and leaving it without auto-merge would be a second fault on top of gh's. The exit code stays gh's so the first fault isn't hidden.

### 9. A repository whose rules fail the check

When the base branch's rules don't require an approval that a push dismisses, the PR is created and the command exits 1, with `approval_rule`'s own message ("turn on auto-merge by hand") followed by a closing line that says why auto-merge is not on and gives no command to run (decision 14).

Alternatives rejected:

- **Check the rules before creating, and refuse to create.** It needs the base branch and repository before gh has resolved them (decision 1), and it would stop a session opening any PR in a repository whose ruleset isn't set up, where today it can.
- **Exit 0 with a warning.** Every organization repository is meant to have the ruleset, so a missing one is a fault someone should see. A session that reads only the exit code would report the PR as fully set up when it isn't. The cost of exit 1 is that in such a repository every create "fails", though the PR is fine; the message says so, and says not to create it again.

This one changes observable behaviour (Open Questions, settled).

### 10. At a terminal

Capturing stdout means gh's stdout is not a terminal, and gh then prompts for nothing: a create without `--title` and a body, or `--fill`, fails with gh's own message about what to give. stdin and stderr stay the caller's, so `--body-file -` and gh's progress lines work as before.

Alternatives rejected:

- **Capture only when stdout isn't a terminal**, and pass straight through otherwise. A person at a terminal would then get no auto-merge and no report of it, silently, from a command documented to turn it on.
- **Run gh on a pseudo-terminal** and copy its output. A new dependency (`script` differs between Linux and macOS) for a use nobody has: `gh-app` is the sessions' tool, and the guard already asks before a create with no body.
- **Let gh prompt, then find the PR with `gh pr view`** for the branch. It needs the head and repository parsed from the arguments (decision 1's first rejected alternative).

This one does too (Open Questions, settled).

### 11. The plan carried the two files whole

The planner built the script and its tests and handed them over as files, as in the `app-approve` change. The script's reading of words and its failure paths are fiddly enough that a description would leave the coder to rediscover them. `packages/` holds them now, with decisions 12 to 14 added, and the copies are deleted.

### 12. An unwritable stdout doesn't end the command

Under errexit a failed write of the URL, or SIGPIPE, would end the script after gh opened the PR, with no auto-merge and no report. So the write is in a subshell, where SIGPIPE ends only the subshell. When it fails, what gh printed goes to stderr, the script goes on, and an exit of 0 becomes 1. The tests give the script SIGPIPE's default action, since a parent that ignores it would hide the case.

### 13. Nothing may follow a help or version option before the subcommand, or an empty word

The script compares its first two words, and gh finds the subcommand elsewhere in two ways. Run on gh 2.104.0 with a local command: `gh config --help list --help=false` runs `list`, and `gh config "" list` reaches `list` with the empty word as its argument. By the same parsing, `gh-app pr --help merge 12 --admin --help=false` and `gh-app pr --help create --draft --help=false` would pass every check, and so would `gh-app pr "" merge --admin`; no real create or merge was run. So a word after `-h`, `--help` or `--version` in the first place, or the second after `pr`, is refused, and so is an empty word there. `gh-app pr --help`, `gh-app -h` and `gh-app --version` alone pass.

Alternative rejected: **refuse only a later `--help=false`.** It needs every spelling gh reads as false, and nothing after a leading help option is of use.

### 14. The command to run is printed only when it can succeed

A refusal (not the App's PR, a draft, rules that don't require an approval that a push dismisses) would only be repeated by `gh-app pr merge --auto`, and the rules' message says to turn auto-merge on by hand, which a command to run contradicts. So `own_ready_pr` and `approval_rule` set `refusal` to why when they refuse, and leave it alone when a read fails. `pr create` ends a refusal with `<url> is open, but auto-merge is NOT on: <why>. Don't create it again`, and keeps the command for a failed read or a failed `gh pr merge`. `pr merge` prints what it did before.

## Risks / Trade-offs

- **A project that asks before, or denies, `gh-app pr merge *` and allows `gh-app pr create *`** gets auto-merge turned on with no prompt for it. → No module rule does this: the module allows both. The auto-merge passes the same checks, from the same functions, as the command the project restricted, and GitHub still holds the merge for the approval. The README row and the hand-off issue say that create turns auto-merge on, so a project that wants a prompt puts its rule on `gh-app pr create *`.
- **gh merges at once a PR that nothing blocks**, failing checks included. → `approval_rule` runs first and fails closed; with a required approval missing, GitHub reports the PR as blocked. What remains is the case `pr merge --auto` already has: a ruleset that lists the App as a bypass actor. Not widened by this change.
- **The reading of the words differs from gh's** in some spelling. → Decision 4's table: every direction ends in a refusal, a loud exit 1, or a PR that is right. The draft check on the created PR is the backstop for the one that matters.
- **gh runs without the App's token on the help path.** → It gets fixed words (decision 6). A test checks that gh is called once with exactly `pr create --help`.
- **A later gh prints something else on stdout**, or `GH_FORCE_TTY` is set and changes it. → The whole-stdout rule fails closed: no auto-merge, exit 1, the message naming the command to run. The module's gh moves with its lock, and the stand-in can't notice; the live checks in tasks.md are repeated when a gh update touches `pr create`.
- **A session ignores the exit code**, or reads only stdout. → The URL is still there, so its next steps work, but the PR has no auto-merge. The conventions keep a step that confirms auto-merge (hand-off issue).
- **A session takes exit 1 for "no PR" and creates again.** → gh refuses a second PR for the same branch (checked in gh's source), and the message says not to.
- **The branch moves between the create and the auto-merge.** → The merge is pinned to the head read, so gh refuses it; reported with the command to run.
- **The approver can't be asked for a review in some repository.** → gh fails. If before creating, nothing exists and the session gives `--reviewer` itself; if after, auto-merge is still turned on and gh's exit code shows.
- **Projects on an older pin** have a `gh-app pr create` that does none of this. → The conventions must stay right for both: the hand-off issue asks for wording where the manual steps remain as "confirm, and do it if it isn't done", which is harmless with the new `gh-app` (the approver is already asked, and turning auto-merge on again is assumed to succeed; a live check covers it).
- **A person at a terminal loses gh's prompts** (decision 10). → gh says what to give. `gh pr create` with one's own account is unchanged outside a session.
- **The stand-in isn't gh.** → The tests prove the script's logic, not gh's behaviour; the assumptions above are listed, and each has a live check.

## Migration Plan

Nothing to migrate in this repository. Projects get the new `gh-app` with their next `coldlogic-devenv` update PR. To go back, revert the commit: `pr create` falls through to gh again.

The conventions change in `claude-plugins-coldlogic` lands after this merges, worded for both pins.

## Open Questions

Both are settled with the recommended answer, which the specs, the code and the tasks follow. The main session settled them and told the user.

1. **Exit code when the PR is created in a repository whose rules don't require an approval that a push dismisses.** Recommended: exit 1 with the message, as for every other auto-merge failure (decision 9). The other answer, exit 0 with a warning, changes one branch of the create block, one requirement's scenario, and the two `(w)` cases about the rules.
2. **`gh-app pr create` at a terminal.** Recommended: it never prompts (decision 10). The other answer, passing straight through when stdout is a terminal, adds a branch before the capture, drops the scenario "No title at a terminal", and leaves terminal use without auto-merge.
