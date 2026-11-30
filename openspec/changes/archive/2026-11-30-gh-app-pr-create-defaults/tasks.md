# Tasks

Make only the edits below, at the anchors named, with Edit and Write. Don't reformat, reorder or rename anything else. Find each anchor by its text; line numbers are from `034f1bc` and may have moved.

The plan gave two files whole, `gh-app.sh` and `gh-app-test.sh`, built and run while planning (design.md, "Checked, and how"). Tasks 1.1 and 1.2 put them in `packages/` and checked that they matched; 1.2's fix for an unwritable stdout, 1.4 and 1.5 changed them since. The plan's copies are deleted.

Never run `gh-app pr create`, `gh-app pr new` or `gh-app pr merge` to try something out: each acts on GitHub. Every check here uses the stand-ins, which send nothing.

The wrapper's tests: `devenv shell --quiet -- bash packages/gh-app-test.sh packages/gh-app.sh`. It prints an `ok` or `FAIL` line per check and ends `N passed, M failed`. The output is long; to keep it, redirect it to `"$TMPDIR/gh-app-test.log"` and read the end of that. Don't pipe it.

The guard's tests need `python3`, which the developer shell doesn't have; they run in the gate (group 4).

If a count differs from the one a task gives, don't chase the number: list the `FAIL` lines and compare them with what the task says may fail. Anything else failing means this branch differs from the one the plan was checked against. Stop and report it.

## 1. `gh-app pr create`

Do 1.1 first: its new cases fail until 1.2 is in, which shows they test something.

- [x] 1.1 Write `packages/gh-app-test.sh` with the plan's content. Against `034f1bc`, with 1.4 and 1.5 in, `git diff --stat` shows 475 insertions and 1 deletion: the stand-in answers `pr create`, `pr new` and `pr merge`; a `create` section with cases (v), (t), (u), (w), (x) and (y) sits between the `merge` section and "everything else"; (p) gains four commands that must pass through untouched; and (r)'s first list gains `pr -R o/r create --draft` and `pr --repo=o/r new -d` (the changed line); case (z) follows (r). Verify: run the wrapper's tests against the script as it was before 1.2: it ends with a non-zero `failed` count, every `FAIL` line starts `(v)`, `(t)`, `(u)`, `(w)`, `(x)`, `(y)` or `(z)`, and every `(a)` to `(s)` line is `ok`. Those pin how `pr approve`, `pr review`, `pr merge` and everything else behave today, and must stay `ok` after 1.2.

- [x] 1.2 Write `packages/gh-app.sh` with the plan's content. Against today's file it adds: one example line and one paragraph in the header comment; `create_words` and the block that refuses by the arguments, after the `pr review` block; `own_ready_pr`, `approval_rule` and the block that creates, after the `pr approve` block; and it replaces the `pr merge` block's inline read of the PR and ruleset check with calls to the two functions. The loop at the top that refuses options before the subcommand changes as task 1.4 says. Nothing else changes. Verify: the wrapper's tests end `1392 passed, 0 failed`, with 1.4 and 1.5 in.

  What each part protects. Don't reorder or loosen any of it:

  - **`create_words` skips every value-taking option's value, in each spelling.** Threat: a title or body that looks like an option (`--title -d`, `--body "-r x"`) read as one, the fault of #121. Invariant: a word is a draft, `--web`, help, a dry run or a reviewer only where gh's own parser would read it as that option; a word after `--` never is.
  - **The last occurrence of a boolean wins, and only pflag's true spellings turn one on.** Invariant: `--draft=false --draft` is a draft and `--draft --draft=false` isn't, as in gh.
  - **The draft and `--web` refusals come before the help path and before the key.** Threat: `--web` opens the form in the browser as whoever is signed in, not the App. Invariant: neither reaches gh, with or without `--help`, and needs no key to be refused.
  - **The help path runs `exec gh pr "$2" --help`, not `exec gh "$@"`.** Threat: this runs before `GH_TOKEN` is exported, so gh would use the user's own credentials; a word this script takes for help and gh doesn't would then open the PR as the user, which the guard exists to prevent. Invariant: no word the session wrote reaches a gh that has no App token.
  - **`reviewer=(--reviewer "$approver")` goes before `"${@:3}"`, as two words.** Threat: after the session's words, a `--` among them would make it an argument and the call fail; joined into one word, an approver value could become an option. Invariant: the approver's name is only ever the value of `--reviewer`.
  - **`created="$(gh ...)" || code=$?`, then `(printf '%s\n' "$created")` before anything else, in a subshell.** Threat: a closed stdout, or SIGPIPE from a reader that has gone, ending the script with the PR open, no auto-merge and no report. Invariant: an unwritable stdout makes the exit non-zero and never skips auto-merge or its report; otherwise stdout is exactly what `gh pr create` printed, and the URL is out even when a later step fails.
  - **The URL pattern is matched against the whole of `$created`.** Threat: a dry run's text, or any other output, holding some other PR's URL on a line, and auto-merge turned on for that PR. Invariant: the PR auto-merged is the one gh just created; the repository and number that go into the `gh` calls come only from a value of the expected shape. Bash's `=~` doesn't treat a newline as a line end, so don't change it to a per-line match.
  - **`exit "$code"` when gh failed with no URL, before any other call.** Invariant: nothing is read or merged for a PR that doesn't exist, and gh's own exit code and message are the caller's.
  - **`own_ready_pr`, then `approval_rule`, then `gh pr merge`, in one `||` chain.** Threat: gh merges at once, auto-merge or not, a PR that nothing blocks (failing checks don't block it), so `--auto` on a branch with no required approval is a merge without review. Invariant: `gh pr merge --auto` never runs unless the PR is the App's, not a draft, and its base branch's rules require an approval that a push dismisses; an unreadable PR or ruleset refuses. This is the same code `pr merge --auto` runs.
  - **`--match-head-commit "$head"`.** Invariant: auto-merge is for the commit that was read, not whatever the head is by then.
  - **`gh pr merge ... >&2`.** Invariant: stdout holds the URL alone, so a caller that captures it gets the URL.
  - **`own_ready_pr` and `approval_rule` `return 1`, never `exit`.** Invariant: `pr create` always reaches the line that says the PR is open, that it must not be created again, and the command to run or, when `refusal` is set, why a check refused. `pr merge` calls them with `|| exit 1`, so its behaviour is what it was.
  - **Every path through the create block ends in `exit`.** Invariant: `pr create` never reaches the `pr merge` block or `exec gh "$@"` at the end of the file.

- [x] 1.3 Documentation for the wrapper, three edits. Verify each by reading the changed line back; the gate's `openspec validate` step checks the spec file.

  (a) `README.md`, the `packages/gh-app.nix` row of the table (it starts ``| `packages/gh-app.nix` | `gh-app <gh args>`: one `gh` call as``). After the sentence ending ``since GitHub then holds the merge until that approval is in.`` and before ``` `gh-app pr approve <number> [-R owner/repo]` is the only way the App approves ```, insert: ``` `gh-app pr create` (and its alias `pr new`) opens a session's PR as it must be: it adds `--reviewer` with the approver (`GH_APP_APPROVER`, default `derekjw`) unless a reviewer is given, refuses a draft and `--web` before the key is read, and then turns on squash auto-merge for the new PR through the same checks as `pr merge --auto`. It captures gh's stdout to read the PR's URL, so gh never prompts: give `--title` and a body, or `--fill`. The URL is all it prints on stdout; when the PR is open and auto-merge couldn't be turned on, it exits non-zero and says why on stderr, with the command to run (`gh-app pr merge <n> -R <owner/repo> --auto --squash`) when a read or the merge call failed rather than a check refusing, and the PR must not be created again. `gh-app pr merge <n> --disable-auto` turns auto-merge off for a PR that must not merge on approval. ``` Keep the row on one line.

  (b) `openspec/specs/gh-app/spec.md`, the Purpose paragraph (line 4). A delta can't change a Purpose, so edit it here. Replace ``` `gh-app pr merge` adds checks so a session can merge only the App's own approved PRs, ``` with ``` `gh-app pr create` opens a PR with the approver asked for a review and squash auto-merge on, `gh-app pr merge` adds checks so a session can merge only the App's own approved PRs, ```. Change nothing else in that file; the requirements come from the delta at archive.

  (c) Nothing in `packages/gh-app.nix` or `scripts/check.sh` changes: the build already runs `gh-app-test.sh` against `gh-app.sh`. Confirm by reading `packages/gh-app.nix` that its `tested` derivation still names `./gh-app-test.sh` and `./gh-app.sh`.

- [x] 1.4 In `packages/gh-app.sh`, the loop over the first two words: refuse an empty word, and any word after `-h`, `--help` or `--version`, in the command's place or in `pr`'s subcommand's. Threat: gh runs the subcommand behind them (`gh-app pr --help merge 12 --admin --help=false`), past every check here. Invariant: the subcommand gh runs is the one the checks see. Verify: case (z) passes, and all its refusals fail against the script without the change. Update the header comment and the README row's sentence on an option before the subcommand.

- [x] 1.5 In `packages/gh-app.sh`, `own_ready_pr` and `approval_rule` set `refusal` to why when they refuse, and `pr create`'s closing line then gives that reason and no command to run. Threat: two conflicting instructions, one of them a command that would be refused again. Invariant: the command is printed only for a failed read or a failed `gh pr merge`, and `pr merge`'s messages don't change. Verify: the `(w)` cases for each refusal pass, and fail against the script without the change.

## 2. The guard's wording

No decision of the guard changes, and no allow rule: `gh-app pr create *` is already allowed, and the guard already leaves it to the rules. The rows that allow `gh-app pr new -t x -fd` and `gh-app pr create --title t -fd` in `packages/claude-guard-test.py` stay as they are: the guard doesn't refuse a draft, `gh-app` does.

- [x] 2.1 In `packages/claude-guard.py`, in `forbidden_from()`, the `if head == "gh-app":` branch: the comment only. Replace the eight comment lines that start `# The App's approval counts toward the ruleset's one required` and end `# here: the rules decide.` with the block below. Protects: the comment is what a later reader trusts when asking whether `gh-app pr create` should be denied; it must say that create turns on auto-merge and why that is left to the rules. Verify: `git diff packages/claude-guard.py` shows only comment lines changed; the gate's `guard tests` step passes (group 4).

  ```python
          # The App's approval counts toward the ruleset's one required
          # approval, so it approves only through `gh-app pr approve`, and
          # merges only through `gh-app pr merge`, or through the auto-merge
          # `gh-app pr create` turns on for the PR it opens: each wrapper
          # checks the PR first (approve: open, not a draft, a developer team
          # member's, the App's own review on its head; merge and create:
          # the App's own, not a draft, the ruleset, the head it read).
          # `pr review --approve` and the API would skip that. No wrapper
          # command is denied here: the rules decide.
  ```

- [x] 2.2 In `README.md`, the `packages/claude-guard.py` row of the table. Replace ``(it merges through `gh-app pr merge` and approves through `gh-app pr approve`, which check the PR first)`` with ``(it merges through `gh-app pr merge`, turns on auto-merge through that or `gh-app pr create`, and approves through `gh-app pr approve`, which check the PR first)``. Keep the row on one line. Verify: the row is still one line and the new text reads back as written.

## 3. The hand-off issue's text

- [x] 3.1 Write the body of the hand-off issue for `coldlogicsolutions/claude-plugins-coldlogic` to `"$TMPDIR/handoff-92.md"` and give its path in the report; the main session files it. Don't file it. It must say:

  - What changed: from the `coldlogic-devenv` revision that carries this change, `gh-app pr create` asks the approver (`derekjw`) for a review unless a reviewer is given, refuses `--draft` and `--web`, and turns on squash auto-merge for the new PR. It prints the PR's URL alone on stdout and never prompts. When the PR is open and auto-merge couldn't be turned on it exits non-zero and says why, with the command to run unless a check refused; the PR must not be created again. `gh-app pr merge <n> --disable-auto` turns auto-merge off.
  - What to change: `github-identity.md`, `pull-requests.md`, and `process.md` steps 15 and 16, which tell the session to pass `--reviewer derekjw`, not to open a draft, and to run `gh-app pr merge <n> --auto --squash` after creating.
  - The constraint: a project stays on its `coldlogic-devenv` pin until its update PR merges, so the conventions must be right for a `gh-app` with and without this change. Ask for wording along these lines: open the PR with `gh-app pr create --title ... --body-file ...`; then confirm that `derekjw` is a requested reviewer and that auto-merge is on (`gh-app pr view <n> --json reviewRequests,autoMergeRequest`), and for whichever is missing run `gh-app pr edit <n> --add-reviewer derekjw` or `gh-app pr merge <n> --auto --squash`. With the new `gh-app` both are already done and the confirmation is one read. `gh-app pr edit` isn't in the module's allow list, so on an older pin that one step asks; say so, or leave the choice of command to that repository.
  - That a non-zero exit from `gh-app pr create` with a URL on stdout means the PR exists: read stderr and run the command it gives, don't create again.
  - That a project whose own rules ask before `gh-app pr merge *` should put the same rule on `gh-app pr create *`, since create now turns auto-merge on.
  - A link to coldlogicsolutions/coldlogic-devenv#92 and to this change's PR.

  Verify: the file exists, names the three documents and both steps, and gives wording that works on an older pin.

## 4. The gate

- [x] 4.1 Run `devenv shell --quiet -- openspec validate gh-app-pr-create-defaults --strict` and fix anything it reports in this change's files. Verify: it reports the change valid.
- [x] 4.2 Run the gate on its own, `devenv shell --quiet -- scripts/check.sh` (to keep its output, redirect it to `"$TMPDIR/check.log"` and read that; don't pipe it). Verify: it ends `check: all passed`. `build: shell` builds `gh-app`, which runs `gh-app-test.sh` inside the build. `guard tests` covers 2.1 and prints `2266/2266 passed`, as it did before the change: no guard case is added. `shellcheck` covers `packages/gh-app.sh` and `packages/gh-app-test.sh`.

## Workflow follow-up

- This change closes coldlogicsolutions/coldlogic-devenv#92 once merged.
- The two open questions in design.md follow their recommended option here. A different answer to the first (exit 0 when the rules don't require an approval) changes one branch of the create block, the scenario "A branch without the approval rule" and the two `(w)` cases about the rules; to the second (prompts at a terminal) it adds a branch before the capture and drops the scenario "No title at a terminal".
- The main session files the hand-off issue from 3.1 in `coldlogicsolutions/claude-plugins-coldlogic`, and archives this change after review.

### Live checks (manual, tracked in an issue)

To run by hand once this is merged, on a throwaway branch in a repository the ruleset covers. None of them holds this change's merge. Repeat the first three when a gh update changes `pr create` or `pr merge`.

- `gh-app pr create --title t --body b`: stdout is the PR's URL alone; `gh-app pr view <n> --json reviewRequests,autoMergeRequest,isDraft` shows `derekjw` requested, auto-merge on with the squash method, and not a draft. The PR is not merged: it waits for the approval.
- `gh-app pr merge <n> --auto --squash` on that PR again: confirm it succeeds, as design.md assumes, so the older conventions still work.
- `gh-app pr create --title t --body b` again on the same branch: gh refuses with "already exists", the exit code is gh's, and there is no second PR.
- `gh-app pr create --title t --body b --reviewer <someone else>`: only that reviewer is requested.
- `gh-app pr create --dry-run --title t --body b`: gh's text on stdout, no PR, exit 0. Note whether the text shows the reviewer.
- `gh-app pr create --draft --title t --body b` and `--web`: refused, nothing created.
- At a terminal, `gh-app pr create` with no title: gh fails without prompting. Also `gh-app pr create --editor`: note what gh says.
- In a repository with no ruleset on the base branch: the PR is created, the exit code is 1, and stderr gives the reason and no command.
- In a repository that doesn't allow auto-merge: the PR is created, the exit code is 1, and stderr has GitHub's message and the command.
- In a session: `devenv shell --quiet -- gh-app pr create --title t --body-file "$TMPDIR/body.md"` runs without a prompt, and auto mode's classifier doesn't stop it (the case in #92's comment).
