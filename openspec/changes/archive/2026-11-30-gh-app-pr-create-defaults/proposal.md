# Proposal

## Why

Every PR a session opens must ask `derekjw` for a review, be ready for review and not a draft, and have squash auto-merge turned on. Today these are three things the session has to remember (github-identity.md, pull-requests.md, and steps 15 and 16 of process.md), and sessions forget them. Auto-merge is also the step most likely to be lost: in a gridrunner session, Claude Code's auto mode classifier denied `gh-app pr merge 15 --auto --squash` and the PR stayed open without it (coldlogicsolutions/coldlogic-devenv#92, with its comment).

Doing the three in `gh-app pr create` removes the steps instead of policing them.

## What Changes

- `gh-app pr create`, and gh's alias `gh-app pr new`, add `--reviewer <approver>` when the call gives no reviewer. The approver is `GH_APP_APPROVER`, default `derekjw`, as for `gh-app pr merge`.
- They refuse a draft (`--draft`, `-d`, in every spelling gh reads) and `--web`, before the key is read or a token minted.
- After gh creates the PR they turn on squash auto-merge for it, through the same checks as `gh-app pr merge --auto`: the App's own PR, not a draft, a base branch whose rules require an approval that a push dismisses, and the head commit pinned.
- The PR's URL is the only thing on stdout. When the PR is open and auto-merge couldn't be turned on, the reason goes to stderr, with the exact command to run (`gh-app pr merge <n> -R <owner/repo> --auto --squash`) when a read or the merge call failed rather than a check refusing, and the exit code is non-zero. The PR stands; create isn't made idempotent.
- `--help` prints gh's help and creates nothing, needing no key. With `--dry-run` gh creates nothing, so nothing is auto-merged.
- **BREAKING** for a person at a terminal: `gh-app pr create` no longer prompts. gh's stdout is captured to read the new PR's URL, so gh runs as it does in a script and needs `--title` and a body, or `--fill`. Sessions already call it that way (the guard asks for any create without a body).
- **BREAKING**: `gh-app pr create --draft` and `--web`, which passed straight to gh, are refused.
- An empty command word, an empty subcommand of `pr`, and any word after a leading `-h`, `--help` or `--version` are refused before the key is read: gh would run the subcommand behind them, past the checks of `pr create`, `pr merge` and `pr review`. `gh-app pr --help`, `gh-app -h` and `gh-app --version` alone still pass.
- There is no flag to skip auto-merge. A PR that must not merge on approval has it turned off afterwards with `gh-app pr merge <n> --disable-auto`.
- No guard decision and no allow rule changes. Two guard texts that say the App merges only through `gh-app pr merge` are corrected.

Out of scope: #120 and #121, the guard's own reading of `-Ro/r` and of bodies. The new reading of `pr create`'s words is in `gh-app.sh` and doesn't share their code or their faults.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `gh-app`: new requirements for `pr create` (the default reviewer, the draft and `--web` refusals, auto-merge on the new PR, what is printed and returned when part of it fails, help and dry runs). "Auto-merge needs a ruleset that requires approval" now covers the auto-merge `pr create` turns on, "Options go after the subcommand" lists the new refusals among those made before the key is read and lets a help or version option pass only as the last word; the new "Nothing hides the subcommand" refuses words after one and empty words, and "An unwritable stdout doesn't end a create" is new too; "gh-app's tests gate its build" covers `pr create`.
- `claude-guard`: "The App merges and approves only through its wrapper commands" says the App turns on auto-merge through `gh-app pr create` too, and that the guard leaves it to the rules. No decision changes.

## Impact

- `packages/gh-app.sh`: a reader for `pr create`'s words, a block that refuses by them, a block that creates and turns on auto-merge, and the merge block's author, draft and ruleset checks moved into two functions both use. The header comment.
- `packages/gh-app-test.sh`: the gh stand-in answers `pr create`, `pr new` and `pr merge`; new cases (t) to (z). They run when `packages/gh-app.nix` builds, which needs no change.
- `packages/claude-guard.py` (a comment), `README.md` (two rows), `openspec/specs/gh-app/spec.md` (its Purpose; the requirements come from the delta).
- Projects: every project picks this up with its next `coldlogic-devenv` pin. A session that still runs `gh-app pr merge <n> --auto --squash` after creating keeps working: turning auto-merge on twice is harmless.
- A project whose own rules ask before or deny `gh-app pr merge *` while allowing `gh-app pr create *` would get auto-merge turned on with no prompt. No module rule does that (the module allows both), and the checks made are the same ones (design.md, Risks).
- `coldlogicsolutions/claude-plugins-coldlogic`: github-identity.md, pull-requests.md and process.md steps 15 and 16 describe the three manual steps. They need rewording that stays right for projects on an older pin; a hand-off issue carries it (tasks.md, Workflow follow-up).
