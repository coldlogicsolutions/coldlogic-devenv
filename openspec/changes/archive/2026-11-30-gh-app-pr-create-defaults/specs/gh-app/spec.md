# Spec Delta

## ADDED Requirements

### Requirement: A new PR asks the approver for a review
`gh-app pr create`, and gh's alias `gh-app pr new`, SHALL add `--reviewer` with the approver (`GH_APP_APPROVER`, default `derekjw`) when the call gives no reviewer with a value, and SHALL add none when it gives one. The reviewer SHALL be read as gh reads options: in any spelling, never from another option's value, and never after `--`. The added option SHALL come before the call's own words, which reach `gh` unchanged and in order.

Tested by: `gh-app-test.sh`, cases (u) and (v).

#### Scenario: No reviewer given
- **WHEN** a session runs `gh-app pr create --title t --body b`
- **THEN** `gh` gets `pr create --reviewer derekjw --title t --body b`

#### Scenario: The alias
- **WHEN** a session runs `gh-app pr new --title t --body b`
- **THEN** `gh` gets `pr new --reviewer derekjw --title t --body b`, and everything else is as for `pr create`

#### Scenario: A reviewer given
- **WHEN** a session runs `gh-app pr create` with `-r alice`, `-ralice`, `-r=alice`, `--reviewer alice`, `--reviewer=alice`, `-fr alice` or `--reviewer alice,bob`
- **THEN** `gh` gets the arguments as given, with no other reviewer

#### Scenario: A value that looks like a reviewer
- **WHEN** a session runs `gh-app pr create` with `--title -r`, `-t -r --body x`, `--title=-ralice`, `-b -ralice`, `--body --reviewer=alice` or `--fill -- -r alice`
- **THEN** no reviewer is given, and `--reviewer derekjw` is added

#### Scenario: An empty reviewer
- **WHEN** a session runs `gh-app pr create --title t` with `--reviewer=`, `--reviewer ""` or `-r ""`
- **THEN** `--reviewer derekjw` is added

#### Scenario: Another approver
- **WHEN** `GH_APP_APPROVER` is `alice` and a session runs `gh-app pr create --title t --body b`
- **THEN** `gh` gets `pr create --reviewer alice --title t --body b`

### Requirement: A draft and --web are refused
`gh-app pr create` and `gh-app pr new` SHALL refuse a call that asks for a draft or for `--web`, naming the word, before `gh` runs. The words SHALL be read as gh reads options: `--draft`, `-d`, `--web` and `-w`, alone, in a cluster, or with a value gh reads as true; the last occurrence wins; another option's value and a word after `--` are neither. A draft or `--web` SHALL be refused even with `--help` or `--dry-run`.

Tested by: `gh-app-test.sh`, case (t).

#### Scenario: A draft
- **WHEN** a session runs `gh-app pr create` with `--draft`, `-d`, `--draft=true`, `-d=1`, `-fd`, `-dt x`, `--draft=false --draft` or `--title x -d`
- **THEN** it exits 1, names the word on stderr, prints nothing on stdout, and `gh` is never run

#### Scenario: The browser
- **WHEN** a session runs `gh-app pr create` with `--web`, `-w`, `--web=true`, `-fw` or `--web=false -w`
- **THEN** it exits 1, says the browser would open the PR as the user, and `gh` is never run

#### Scenario: Set to false
- **WHEN** a session runs `gh-app pr create` with `--draft=false`, `-d=false`, `-d=0`, `--draft --draft=false`, `-fd=false` or `--web=false`
- **THEN** it isn't refused, and `gh` gets the words after `--reviewer derekjw`

#### Scenario: A value that looks like a draft
- **WHEN** a session runs `gh-app pr create` with `--title -d`, `--title=-d`, `-t -d`, `-t-d`, `-t=-d`, `--body -w`, `-ft -d`, `--label -d`, `-R -d` or `--fill -- -d`
- **THEN** it isn't refused, and `gh` gets the words after `--reviewer derekjw`

#### Scenario: With help or a dry run
- **WHEN** a session runs `gh-app pr create --fill --draft --help`, `gh-app pr create -w --help` or `gh-app pr create --dry-run --draft`
- **THEN** it is refused as a draft or as `--web`, and `gh` is never run

### Requirement: A new PR gets squash auto-merge
After `gh` creates the PR, `gh-app pr create` and `gh-app pr new` SHALL turn on squash auto-merge for it. The PR SHALL be the one whose URL `gh` printed, whatever `-R`, `GH_REPO` or the branch named, read by its number and repository. Auto-merge SHALL be turned on only after the author, draft and ruleset checks of `gh-app pr merge --auto` pass, pinned to the head commit read. There SHALL be no option to create without it.

Tested by: `gh-app-test.sh`, case (v).

#### Scenario: A PR on a protected branch
- **WHEN** a session runs `gh-app pr create --title t --body b`, `gh` prints `https://github.com/coldlogicsolutions/r/pull/12`, and the base branch's rules require an approval that a push dismisses
- **THEN** `gh` is called, in this order, to create the PR, to read PR 12 of `coldlogicsolutions/r`, to read the base branch's rules, and as `pr merge 12 --repo coldlogicsolutions/r --auto --squash --match-head-commit <head>`; the command exits 0

#### Scenario: Another repository
- **WHEN** a session runs `gh-app pr create --title t --body b -R other-org/r.x_y` and `gh` prints `https://github.com/Other-Org/r.x_y/pull/12`
- **THEN** PR 12 is read, and auto-merge turned on, in `Other-Org/r.x_y`

#### Scenario: Turning it off afterwards
- **WHEN** a PR must not merge on approval
- **THEN** the session runs `gh-app pr merge <number> --disable-auto` after creating it; `gh-app pr create` takes no option for it

### Requirement: pr create prints the URL and asks nothing
`gh-app pr create` and `gh-app pr new` SHALL print on stdout what `gh pr create` printed there, which for a PR is its URL, and nothing else: its own messages, and what `gh pr merge` prints, SHALL go to stderr. `gh` SHALL run with its stdout captured, so it prompts for nothing and opens no editor, and with the caller's stdin and stderr.

Tested by: `gh-app-test.sh`, case (v).

#### Scenario: The URL alone
- **WHEN** a create succeeds and auto-merge is turned on
- **THEN** stdout is the PR's URL and one newline, and stderr is empty unless `gh` wrote to it

#### Scenario: gh pr merge's own words
- **WHEN** `gh pr merge` prints a line while turning auto-merge on
- **THEN** the line is on stderr, and stdout is still the URL alone

#### Scenario: A body from stdin
- **WHEN** a session runs `gh-app pr create --title t --body-file -` with the body on stdin
- **THEN** `gh` reads that body from its stdin

#### Scenario: No title at a terminal
- **WHEN** a person runs `gh-app pr create` at a terminal with no title or body
- **THEN** `gh` doesn't prompt; it fails as it does in a script, saying what to give, and its exit code is the command's

### Requirement: A PR left without auto-merge is reported
When `gh` created the PR and auto-merge couldn't be turned on, `gh-app pr create` and `gh-app pr new` SHALL leave the PR's URL on stdout, exit 1, and say on stderr the reason, that the PR is open without auto-merge and must not be created again. They SHALL give the command to run when a read or `gh pr merge` failed, and none when a check refused. `gh pr merge` SHALL never run when a check before it fails.

Tested by: `gh-app-test.sh`, case (w).

#### Scenario: GitHub refuses auto-merge
- **WHEN** the checks pass and `gh pr merge --auto` fails, as when the repository doesn't allow auto-merge
- **THEN** stdout is the URL, stderr has gh's message and `run: gh-app pr merge 12 -R coldlogicsolutions/r --auto --squash`, and the exit code is 1

#### Scenario: A branch without the approval rule
- **WHEN** the base branch's rules don't require an approval that a push dismisses, or there are none
- **THEN** stdout is the URL, stderr has `pr merge`'s message and a closing line with the same reason and no command to run, the exit code is 1, and `gh pr merge` is never run

#### Scenario: The rules or the PR can't be read
- **WHEN** reading the new PR, or its base branch's rules, fails
- **THEN** stdout is the URL, stderr gives the command, the exit code is 1, and `gh pr merge` is never run

#### Scenario: A draft all the same
- **WHEN** the PR `gh` created is a draft, or isn't the App's
- **THEN** stdout is the URL, stderr says which and gives no command to run, the exit code is 1, and `gh pr merge` is never run

### Requirement: Only a PR gh reports is auto-merged
`gh-app pr create` and `gh-app pr new` SHALL take as the new PR only a stdout from `gh` that is, whole, one GitHub PR URL. When `gh` fails without one, its exit code SHALL be the command's and `gh` SHALL be called no more. When `gh` fails after printing one, auto-merge SHALL still be turned on and the exit code SHALL be gh's. When `gh` succeeds without one, outside a dry run, the command SHALL exit 1.

Tested by: `gh-app-test.sh`, case (w).

#### Scenario: gh fails before creating
- **WHEN** `gh pr create` exits 4 and prints no URL, as when a PR for the branch already exists or the token is refused
- **THEN** the command exits 4 with gh's message, prints nothing on stdout, says nothing about auto-merge, and calls `gh` no more

#### Scenario: gh fails after creating
- **WHEN** `gh pr create` prints the PR's URL and exits 3, as when a reviewer can't be asked or a file can't be attached
- **THEN** auto-merge is turned on, stdout is the URL, stderr says the PR is open with auto-merge on and not to create it again, and the exit code is 3

#### Scenario: gh fails after creating and auto-merge fails too
- **WHEN** `gh pr create` prints the PR's URL and fails, and auto-merge can't be turned on
- **THEN** the command reports the PR as left without auto-merge, as when only auto-merge failed, and exits 1

#### Scenario: Something that isn't one PR URL
- **WHEN** `gh pr create` exits 0 and prints anything but one `https://github.com/<owner>/<repo>/pull/<number>`: nothing, an issue's URL, a URL on another host, `http://`, a PR URL with more after it, a line before the URL, or two URLs
- **THEN** what it printed is shown, the command exits 1 saying no pull request URL was printed and auto-merge was not turned on, and `gh` is called no more

### Requirement: Help and dry runs create nothing
For `gh-app pr create` and `gh-app pr new` with help, read as gh reads options, `gh` SHALL be run as `pr create --help` or `pr new --help` with none of the call's words, no key read and no token minted. With `--dry-run`, read the same way, gh's output and exit code SHALL be the command's and no auto-merge SHALL be attempted, unless all gh printed is one PR URL.

Tested by: `gh-app-test.sh`, case (x).

#### Scenario: Help
- **WHEN** a session runs `gh-app pr create --help`, `-h`, `--title x --help`, `-fh`, `--help=true` or `-R o/r -h`, with or without the App's key
- **THEN** `gh` is run once, as `pr create --help`, with no App token, and the command exits with gh's code

#### Scenario: Help as a value
- **WHEN** a session runs `gh-app pr create` with `--title -h --body x`, `-t --help -b x`, `--help=false --title x` or `--fill -- -h`
- **THEN** it is a create like any other: run as the App, with the reviewer and auto-merge

#### Scenario: A dry run
- **WHEN** a session runs `gh-app pr create --dry-run --title t --body b` and `gh` prints what it would create, a PR's URL on one line of it
- **THEN** `gh` gets `pr create --reviewer derekjw --dry-run --title t --body b`, its text is on stdout, the exit code is gh's, and no PR is read or auto-merged

#### Scenario: A dry run set to false
- **WHEN** a session runs `gh-app pr create --dry-run=false --title t --body b`
- **THEN** it is a create like any other

### Requirement: An unwritable stdout doesn't end a create
When `gh-app pr create` or `gh-app pr new` can't write to stdout, what `gh` printed SHALL go to stderr, auto-merge SHALL still be turned on or reported as left off, and a command that would have exited 0 SHALL exit 1.

Tested by: `gh-app-test.sh`, case (w).

#### Scenario: Closed, or its reader gone
- **WHEN** `gh` creates the PR and stdout is closed, or a pipe whose reader has gone
- **THEN** the URL is on stderr, auto-merge is turned on, and the exit code is 1

#### Scenario: gh failed too
- **WHEN** stdout is closed and `gh` exits 3 after printing the URL
- **THEN** auto-merge is turned on, and the exit code is 3

#### Scenario: Auto-merge refused too
- **WHEN** stdout is closed and auto-merge can't be turned on
- **THEN** stderr has the URL, the reason and, when a read or `gh pr merge` failed, the command to run, and the exit code is 1

#### Scenario: A dry run
- **WHEN** stdout is closed in a dry run
- **THEN** gh's text is on stderr, and the exit code is 1

### Requirement: Nothing hides the subcommand
`gh-app` SHALL refuse an empty word in place of the command, or of the subcommand of `pr`, and any word after `-h`, `--help` or `--version` in either place: `gh` would run the subcommand behind it, past the checks. Both SHALL be refused before the key is read or a token minted.

Tested by: `gh-app-test.sh`, case (z).

#### Scenario: A command behind help or the version
- **WHEN** a session runs `gh-app` with `-h`, `--help` or `--version` followed by any word, or `gh-app pr` with one of them followed by any word, as in `gh-app pr --help merge 12 --admin --help=false`, `gh-app pr --help create --draft --help=false` or `gh-app --version pr review 12 --approve`
- **THEN** it exits 1, says to put the option last, and `gh` is never run, with or without the App's key

#### Scenario: An empty word
- **WHEN** a session runs `gh-app "" pr merge --admin`, `gh-app pr "" create`, `gh-app pr "" merge --admin`, `gh-app ""` or `gh-app pr ""`
- **THEN** it exits 1, says an empty word is refused there, and `gh` is never run, with or without the App's key

## MODIFIED Requirements

### Requirement: Auto-merge needs a ruleset that requires approval
`gh-app pr merge --auto`, and the auto-merge `gh-app pr create` turns on, SHALL skip the approval check. Each SHALL still apply the author, draft and head-commit checks, and SHALL refuse unless the base branch's rules require at least one approval and dismiss stale approvals on push, before `gh pr merge` runs. Each SHALL fail closed when the rules can't be read. `--disable-auto` alone SHALL pass straight to `gh`.

Tested by: `gh-app-test.sh`, cases (m), (v) and (w).

#### Scenario: Auto-merge on a protected branch
- **WHEN** a session runs `gh-app pr merge --auto --squash 12` on the App's PR against a `main` whose ruleset requires an approval that a push dismisses
- **THEN** auto-merge is turned on, pinned to the current head

#### Scenario: Branch without the approval rule
- **WHEN** the base branch's rules don't require an approval that a push dismisses
- **THEN** it refuses and says to turn on auto-merge by hand

#### Scenario: A new PR on a branch without the approval rule
- **WHEN** `gh-app pr create` has created a PR whose base branch's rules don't require an approval that a push dismisses, or can't be read
- **THEN** `gh pr merge` is never run for it, and the PR is reported as left without auto-merge

### Requirement: Options go after the subcommand
`gh-app` SHALL refuse an option before its command, or before the subcommand of `pr` (`gh-app pr -R o/r review 12 --approve`), where it would hide the subcommand from the checks. `-h`, `--help` and `--version` there SHALL pass only as the last word. These refusals, and those of `pr review`, `pr approve` and `pr create` by their arguments, SHALL come before the key is read or a token minted.

Tested by: `gh-app-test.sh`, cases (r), (s), (y) and (z).

#### Scenario: A repository before the subcommand
- **WHEN** a session runs `gh-app pr -R o/r review 12 --approve`, `gh-app pr --repo=o/r approve 12`, `gh-app pr -R o/r create --draft` or `gh-app -R o/r pr review 12 --approve`
- **THEN** it refuses, says to put options after the subcommand, and `gh` is never run

#### Scenario: Help
- **WHEN** a session runs `gh-app pr --help`, `gh-app -h` or `gh-app --version`
- **THEN** `gh` gets the arguments as given

#### Scenario: Refused without the key
- **WHEN** the App's key is missing, or no token can be minted, and a session runs `gh-app pr review 12 --approve`, `gh-app pr approve abc`, `gh-app pr create --draft` or `gh-app pr create -t x -w`
- **THEN** it refuses by the arguments, not for the key or token, and `gh` is never run

#### Scenario: A create without the key
- **WHEN** the App's key is missing, or no token can be minted, and a session runs `gh-app pr create --title t --body b`
- **THEN** it exits 1 for the key or the token, and `gh` is never run, so no PR is opened as anyone else

### Requirement: gh-app's tests gate its build
The `gh-app` package SHALL run its test cases against the script when it builds, with stand-ins for `gh` and `gh-app-token` and no key, network or credentials, and SHALL fail to build when a case fails. The cases SHALL cover every refusal of `pr approve`, its success, `pr merge`, and `pr create`: its refusals, its success, and each way it can leave a PR without auto-merge.

Tested by: `packages/gh-app.nix`.

#### Scenario: A failing case
- **WHEN** a change makes `gh-app pr approve` approve a draft
- **THEN** the developer shell doesn't build

#### Scenario: A failing create case
- **WHEN** a change makes `gh-app pr create` exit 0 after GitHub refused auto-merge
- **THEN** the developer shell doesn't build
