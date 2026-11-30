# gh-app Specification

## Purpose
`gh-app` runs one GitHub CLI command as the coldlogic-ai App rather than the owner's account, so sessions open PRs and issues and comment as `coldlogic-ai[bot]`. `gh-app pr create` opens a PR with the approver asked for a review and squash auto-merge on, `gh-app pr merge` adds checks so a session can merge only the App's own approved PRs, and `gh-app pr approve` is the one way the App approves: only a developer's open PR that the App has reviewed at its head commit.

## Requirements

### Requirement: Commands run as the App
`gh-app <args>` SHALL mint an installation token for the coldlogic-ai App, export it as `GH_TOKEN` (never passing it in argv), and run `gh <args>`. Every developer shell SHALL provide `gh-app`.

Tested by: `gh-app-test.sh`, case (p), with a stand-in for the token; `writeShellApplication` runs shellcheck on both scripts at build time.

#### Scenario: Opening an issue
- **WHEN** a session runs `gh-app issue create --title foo`
- **THEN** the issue is created by `coldlogic-ai[bot]`

### Requirement: A missing key fails clearly
`gh-app` SHALL read the App's private key from `GH_APP_KEY`, defaulting to `~/.config/github/coldlogic-ai.pem`. When the file is missing it SHALL print an error naming the path on stderr, print nothing on stdout, and exit non-zero.

Tested by: `gh-app-test.sh`, case (q).

#### Scenario: No key
- **WHEN** `~/.config/github/coldlogic-ai.pem` doesn't exist and `GH_APP_KEY` is unset
- **THEN** `gh-app pr view 1` exits non-zero with `gh-app: private key not found at ...` on stderr

### Requirement: Installation tokens are minted from a short-lived JWT
`gh-app-token` SHALL sign an RS256 JWT for the App's client ID (`GH_APP_CLIENT_ID`, with a built-in default) that is valid for about ten minutes. It SHALL look up the `coldlogicsolutions` installation and print a fresh installation access token. A failed mint SHALL exit non-zero. When GitHub lists no matching installation or rejects the token request, it SHALL show GitHub's response; a rejected installation lookup (bad JWT, client ID or key) currently exits with only a jq error.

Tested by: none.

#### Scenario: Successful mint
- **WHEN** the key is present and the App is installed on `coldlogicsolutions`
- **THEN** `gh-app-token` prints one token on stdout and exits 0

#### Scenario: App not installed
- **WHEN** the App has no installation on `coldlogicsolutions`
- **THEN** `gh-app-token` exits non-zero and prints GitHub's response on stderr

### Requirement: The installation id is cached safely
`gh-app-token` SHALL cache the installation id in `${GH_APP_CONFIG_DIR:-${XDG_CACHE_HOME:-~/.cache}/coldlogic-ai}/installation`, never in the key's directory. It SHALL ignore a cached value that is a symlink or isn't a number. A cache it can't write SHALL only produce a warning.

Tested by: none.

#### Scenario: Tampered cache
- **WHEN** the cache file holds `1/../../x`
- **THEN** `gh-app-token` ignores it and looks the installation up again

#### Scenario: Read-only cache directory
- **WHEN** the cache directory can't be written
- **THEN** `gh-app-token` warns on stderr and still prints a token

### Requirement: Merges are limited to the App's own approved PRs
`gh-app pr merge` without `--auto` SHALL refuse `--admin`, a PR the App didn't open, a draft, and a PR whose head commit the approver (`GH_APP_APPROVER`, default `derekjw`) didn't approve in their last deciding review. It SHALL merge only that head commit, passing `--match-head-commit`.

Tested by: `gh-app-test.sh`, case (m).

#### Scenario: Someone else's PR
- **WHEN** a session runs `gh-app pr merge 12 --squash` on a PR opened by a person
- **THEN** it refuses, naming the author

#### Scenario: Approved before the last push
- **WHEN** the approver's last approval is on an earlier commit than the head
- **THEN** it refuses, naming the head commit

#### Scenario: Admin override
- **WHEN** a session passes `--admin`
- **THEN** it refuses before running `gh` (it has already minted its token)

#### Scenario: Head moved since the check
- **WHEN** `--match-head-commit` names a commit other than the PR's head
- **THEN** it refuses

#### Scenario: The App's own approval
- **WHEN** only the App has approved the App's PR at its head commit
- **THEN** it refuses: the App's approval is not the approver's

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

### Requirement: The App approves only through gh-app pr approve
`gh-app pr approve <number> [-R owner/repo]` SHALL be the only way `gh-app` approves a PR. It SHALL take one PR number and a repository only, print its usage for `-h` or `--help`, refuse any other argument before running `gh`, and never pass the command to `gh`. `gh-app pr review` with `--approve` or `-a`, in any spelling gh reads, SHALL be refused before `gh` runs, pointing to `gh-app pr approve`; an option's value isn't one.

Tested by: `gh-app-test.sh`, cases (a), (a2), (b), (b2) and (k).

#### Scenario: An approval
- **WHEN** a session runs `gh-app pr approve 12` on a PR that passes every check below
- **THEN** the App's approving review is submitted on PR 12, and the command prints the PR's URL and head commit and exits 0

#### Scenario: Another repository
- **WHEN** a session runs `gh-app pr approve 12 -R coldlogicsolutions/r`, `gh-app pr approve -R coldlogicsolutions/r 12`, `gh-app pr approve 12 -Rcoldlogicsolutions/r` or `gh-app pr approve --repo=coldlogicsolutions/r 12`
- **THEN** PR 12 of `coldlogicsolutions/r` is checked and approved

#### Scenario: An argument it doesn't take
- **WHEN** a session runs `gh-app pr approve` with no number, `abc`, `0`, a URL, two numbers, `12 --body x`, `12 --admin`, or `12 -R` with no repository
- **THEN** it exits non-zero with a message on stderr, and `gh` is never run

#### Scenario: Help for pr approve
- **WHEN** a session runs `gh-app pr approve --help`, `gh-app pr approve 12 -h` or `gh-app pr approve abc --help`
- **THEN** it prints its usage on stdout and exits 0, with no key read, no token minted, and `gh` never run

#### Scenario: Help as the repository
- **WHEN** a session runs `gh-app pr approve 12 -R -h` or `gh-app pr approve 12 --repo=`
- **THEN** it refuses, saying `-R` needs a repository, prints no usage, and `gh` is never run

#### Scenario: Approval through pr review
- **WHEN** a session runs `gh-app pr review 12 --approve`, `-a`, `-ab LGTM`, `-ab"looks good"`, `-a=true`, `--approve=true` or `--body=x -a`
- **THEN** it refuses, names `gh-app pr approve`, and `gh` is never run

#### Scenario: A value that looks like an approval
- **WHEN** a session runs `gh-app pr review 12 --comment` with `--body "-all good"`, `--body -a`, `-ba`, `-F -a` or `--body x -- --approve`
- **THEN** `gh` gets the arguments as given

#### Scenario: A review that doesn't approve
- **WHEN** a session runs `gh-app pr review 12 --comment --body x` or `gh-app pr review 12 --request-changes --body x`
- **THEN** `gh` gets the arguments as given

### Requirement: A review names its kind
`gh-app pr review` SHALL refuse before running `gh` unless it names a review that doesn't approve: `--comment` or `--request-changes`, spelled `-c` or `-r`, in a cluster, or with a value pflag reads as true (`=1`, `=t`, `=true`), read as gh reads options. Without one gh asks which review to give, and offers to approve. `-h` or `--help` that isn't a value SHALL pass, unless it approves.

Tested by: `gh-app-test.sh`, case (k).

#### Scenario: No kind named
- **WHEN** a session runs `gh-app pr review 12`, `gh-app pr review 12 --body x`, `-c=false --body x`, `--comment=0 --body x`, `--comment --comment=false --body x`, where the last occurrence wins as in gh's parser, or `-b -c`
- **THEN** it refuses, says to give `--comment` or `--request-changes`, and `gh` is never run

#### Scenario: A kind in a cluster
- **WHEN** a session runs `gh-app pr review 12 -cb x` or `gh-app pr review 12 -r -b x`
- **THEN** `gh` gets the arguments as given

#### Scenario: Help for pr review
- **WHEN** a session runs `gh-app pr review --help`, `gh-app pr review -h` or `gh-app pr review 12 --body x --help`
- **THEN** `gh` gets the arguments as given, with no key read and no token minted

#### Scenario: Help as a value
- **WHEN** a session runs `gh-app pr review 12 --body -h`
- **THEN** it refuses as naming no kind, and `gh` is never run

### Requirement: Only the organization's PRs are approved
`gh-app pr approve` SHALL refuse a PR whose repository's owner isn't the `coldlogicsolutions` organization, compared without regard to case, before it reads any team or review: the team check means nothing for another owner's PR.

Tested by: `gh-app-test.sh`, case (o).

#### Scenario: Another owner's PR
- **WHEN** PR 12's URL is `https://github.com/o/r/pull/12`
- **THEN** `gh-app pr approve 12` refuses, naming the owner, and reads no team or review

#### Scenario: The organization's name in another case
- **WHEN** PR 12 is in `ColdLogicSolutions/r` and passes every other check
- **THEN** it is approved

### Requirement: Only an open PR by a person is approved
`gh-app pr approve` SHALL refuse a PR that is closed or merged, a draft, one the App opened, and one any other bot opened. It SHALL treat an author it can't read, or one GitHub doesn't mark as not a bot, as a bot. Each refusal SHALL name the reason on stderr, exit non-zero, and submit nothing.

Tested by: `gh-app-test.sh`, cases (c), (d) and (j).

#### Scenario: A merged PR
- **WHEN** PR 12 is merged or closed
- **THEN** `gh-app pr approve 12` refuses and says it isn't open

#### Scenario: A draft
- **WHEN** PR 12 is a draft
- **THEN** it refuses and says so

#### Scenario: The App's own PR
- **WHEN** PR 12 was opened by `coldlogic-ai[bot]`
- **THEN** it refuses, says the App doesn't approve its own PRs, and reads no team

#### Scenario: Another bot's PR
- **WHEN** PR 12 was opened by another App or bot account
- **THEN** it refuses, naming the author as a bot

#### Scenario: An author that can't be read
- **WHEN** the PR's author has no login, or a login that isn't a GitHub user name
- **THEN** it refuses, and the login is never put in an API request

### Requirement: The author must be an active developer team member
`gh-app pr approve` SHALL refuse unless the PR's author is an active member of the `coldlogicsolutions` organization's `developer` team, read from GitHub each time it runs. The organization and team SHALL be fixed, not read from the environment. Any failure to read the membership SHALL refuse. When the team itself can't be read, the message SHALL name the App's organization permission Members: read as the likely cause.

Tested by: `gh-app-test.sh`, case (e).

#### Scenario: A member
- **WHEN** the author's membership of the team has the state `active`
- **THEN** the check passes

#### Scenario: Not on the team
- **WHEN** GitHub has no membership for the author and the team can be read
- **THEN** it refuses and says the author isn't a member of `coldlogicsolutions/developer`

#### Scenario: Invited, not yet a member
- **WHEN** the author's membership has the state `pending`
- **THEN** it refuses and says the membership isn't active

#### Scenario: The App may not read teams
- **WHEN** GitHub answers 404 for the membership and for the team
- **THEN** it refuses and says the App needs the organization permission Members: read

### Requirement: The App must have reviewed the head commit
`gh-app pr approve` SHALL refuse unless the App has a submitted review of its own on the PR's head commit, and the last of them is a comment review or an approval. It SHALL also refuse while a change request of the App's there isn't followed by its approval. A dismissed review, a review by anyone else, a pending review, and a review of an earlier commit SHALL NOT count. A failure to read the reviews SHALL refuse.

Tested by: `gh-app-test.sh`, case (f).

#### Scenario: Reviewed at the head
- **WHEN** the App's only review on the head commit is a comment review
- **THEN** the check passes

#### Scenario: No review
- **WHEN** the App has no submitted review on the head commit, only one on an earlier commit, or only a pending one
- **THEN** it refuses, names the head commit, and says to review first

#### Scenario: Someone else's review
- **WHEN** only a developer has reviewed the head commit
- **THEN** it refuses

#### Scenario: The App requested changes
- **WHEN** the App's review on the head commit requests changes
- **THEN** it refuses

#### Scenario: A reply after a change request
- **WHEN** the App requested changes on the head commit and a comment review of its own follows, as a reply in a review thread creates
- **THEN** it still refuses

#### Scenario: A change request on an earlier commit
- **WHEN** the App requested changes on an earlier commit and has a comment review on the head commit
- **THEN** the check passes

#### Scenario: A dismissed review
- **WHEN** the App's only review on the head commit was dismissed
- **THEN** it refuses, as for no review, and says to review first

#### Scenario: A dismissed change request
- **WHEN** the App left a comment review on the head commit, then requested changes there, and that change request was dismissed
- **THEN** the check passes

### Requirement: The approval is pinned to the head commit checked
`gh-app pr approve` SHALL submit its approval for the head commit it checked, and no other. When the App's approval already stands on that commit it SHALL exit 0 and submit nothing. After approving it SHALL read the PR again; when the head has moved, the PR is closed or a draft, or it can't be read, it SHALL dismiss the approval it just made, say whether that worked and what to do next, and exit non-zero.

Tested by: `gh-app-test.sh`, cases (a), (g), (h) and (i).

#### Scenario: Pinned
- **WHEN** the checks pass on head commit `1111111`
- **THEN** the approval is submitted with that commit's full id

#### Scenario: Already approved
- **WHEN** the App's approval stands on the head commit
- **THEN** it says so, exits 0, and submits nothing

#### Scenario: A push while approving
- **WHEN** the PR's head is another commit after the approval is submitted
- **THEN** the approval is dismissed, and the command exits non-zero saying it was withdrawn and to review the new head before approving again

#### Scenario: Closed or made a draft while approving
- **WHEN** the PR is closed, is a draft, or can't be read after the approval is submitted
- **THEN** the approval is dismissed, and the command exits non-zero saying it was withdrawn and to approve again once the PR is open, or ready for review

#### Scenario: Approving again after a withdrawal
- **WHEN** the App's approval was withdrawn while its comment review on the same head commit stands
- **THEN** `gh-app pr approve` approves again without a new review

#### Scenario: The withdrawal fails
- **WHEN** the head moved and GitHub refuses the dismissal
- **THEN** the command exits non-zero and says to dismiss the App's review by hand

#### Scenario: GitHub refuses the approval
- **WHEN** GitHub rejects the approving review
- **THEN** the command exits non-zero and prints nothing on stdout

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

### Requirement: gh's cache moves when it can't be written
When gh's cache directory (`$XDG_CACHE_HOME/gh`, or `~/.cache/gh` when that is unset or empty), or its nearest existing parent, can't be written, `gh-app` SHALL run `gh` with `XDG_CACHE_HOME` set to `${TMPDIR:-/tmp}/gh-app-cache-<uid>`, made with mode 0700 when missing. Otherwise it SHALL leave the variable as it was. `gh-app-token` SHALL always get the caller's value.

Tested by: `gh-app-test.sh`, case (n); in a sandbox, by hand.

#### Scenario: A CI log in a sandboxed session
- **WHEN** a sandboxed session, which can't write `~/.cache/gh`, runs `gh-app run view <id> -R <owner/repo> --log`
- **THEN** `gh` keeps the log's archive under `$TMPDIR/gh-app-cache-<uid>/gh`, prints the log, and exits 0

#### Scenario: A cache that can be written
- **WHEN** `gh-app issue view 5` runs where `~/.cache/gh`, or the `~/.cache` or home directory it would be made in, can be written
- **THEN** `gh` gets `XDG_CACHE_HOME` as the caller had it, set or unset, no directory is made under `TMPDIR`, and nothing is left in the cache directory or its parent

#### Scenario: The caller's own cache directory
- **WHEN** the caller's `XDG_CACHE_HOME` names a directory that can be written
- **THEN** `gh` gets that value unchanged

#### Scenario: The caller's cache directory can't be written
- **WHEN** the caller's `XDG_CACHE_HOME` names a place that can't be written, or is empty while `~/.cache/gh` can't be written
- **THEN** `gh` gets the directory under `TMPDIR`, and `gh-app-token` still gets the caller's value

#### Scenario: A second call
- **WHEN** `gh-app` runs again with the directory under `TMPDIR` already there
- **THEN** `gh` gets the same directory, with what the first call cached still in it

#### Scenario: A new PR
- **WHEN** `gh-app pr create --title t --body b` runs where gh's cache can't be written
- **THEN** every `gh` call it makes gets the directory under `TMPDIR`, and stdout is the PR's URL alone

### Requirement: The replacement cache directory is private
`gh-app` SHALL use the replacement directory only when `TMPDIR` is an absolute path and the directory is a real directory, not a symbolic link, owned by the user, with mode 0700. When it isn't, or can't be created, `gh-app` SHALL leave `XDG_CACHE_HOME` as it was, print one warning on stderr naming both directories, and run `gh` all the same, also with stderr closed or its reader gone: the exit code and stdout SHALL be gh's.

Tested by: `gh-app-test.sh`, case (n).

#### Scenario: A directory open to others
- **WHEN** gh's cache can't be written and `$TMPDIR/gh-app-cache-<uid>` has mode 0755
- **THEN** `gh` gets `XDG_CACHE_HOME` as the caller had it, stderr has a line starting `gh-app: warning:`, and the directory's mode is not changed

#### Scenario: A link, a file, or another user's directory
- **WHEN** gh's cache can't be written and `$TMPDIR/gh-app-cache-<uid>` is a symbolic link to a directory, a regular file, or a directory another user owns
- **THEN** it is not used and nothing is written through it; `gh` runs with a warning on stderr

#### Scenario: Nowhere to make it
- **WHEN** gh's cache can't be written and `TMPDIR` names a directory that doesn't exist, or is a relative path
- **THEN** nothing is created, and `gh` runs with a warning on stderr

#### Scenario: A warning that can't be printed
- **WHEN** gh's cache can't be written, the replacement directory is refused or `TMPDIR` is relative, and stderr is closed or a pipe whose reader has gone
- **THEN** `gh` runs, and `gh-app` exits with gh's code

#### Scenario: gh's own result stands
- **WHEN** the replacement directory is refused and `gh` then exits 1
- **THEN** `gh-app` exits 1 with gh's message and the warning on stderr, and nothing on stdout
