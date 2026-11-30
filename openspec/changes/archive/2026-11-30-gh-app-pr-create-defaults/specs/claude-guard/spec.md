# Spec Delta

## MODIFIED Requirements

### Requirement: The App merges and approves only through its wrapper commands
The guard SHALL deny `gh-app pr review --approve`, its words read as gh's flag parser reads them so that an option's value doesn't approve, `gh-app alias`, and `gh-app api` calls that merge, enable auto-merge, approve or create a review. It SHALL leave `gh-app pr merge`, `gh-app pr approve` and `gh-app pr create`, which turns on auto-merge for the PR it opens, to the rules, since each wrapper checks the PR first.

Tested by: `claude-guard-test.py`, `gh-app` cases.

#### Scenario: Merge through the API
- **WHEN** a session runs `gh-app api -X PUT repos/o/r/pulls/1/merge`
- **THEN** the guard denies it

#### Scenario: Merge through the wrapper
- **WHEN** a session runs `gh-app pr merge --auto --squash 12`
- **THEN** the guard doesn't deny it

#### Scenario: Auto-merge through pr create
- **WHEN** a session runs `gh-app pr create --title x --body y`, which opens the PR and turns on its auto-merge
- **THEN** the guard doesn't deny it

#### Scenario: Approval through the wrapper
- **WHEN** a session runs `gh-app pr approve 12` or `gh-app pr approve 12 -R o/r`
- **THEN** the guard doesn't deny it

#### Scenario: Approval through pr review
- **WHEN** a session runs `gh-app pr review 12 --approve`, `gh-app pr review 12 -ab LGTM`, `gh-app pr review 12 -ab"looks good"`, `gh-app pr review 12 -a=true`, `gh-app pr review 12 --approve=true`, `gh-app pr review 12 --body=x -a`, `gh-app pr review --approve 12 -R o/r` or `gh-app pr -R o/r review 12 --approve`, with or without an allow rule for `gh-app pr review *`
- **THEN** the guard denies it and names `gh-app pr approve`

#### Scenario: A value that looks like an approval
- **WHEN** a session runs `gh-app pr review 12 --comment` with `--body "-all good"`, `--body "--approve-ish"`, `--body -a`, `-ba`, `-Fa` or `--body x -- --approve`
- **THEN** the guard doesn't deny it

#### Scenario: Approval or dismissal through the API
- **WHEN** a session runs `gh-app api -X POST repos/o/r/pulls/12/reviews -f event=APPROVE -f commit_id=abc` or `gh-app api -X PUT repos/o/r/pulls/12/reviews/5/dismissals -f message=x`
- **THEN** the guard denies it

#### Scenario: A review that doesn't approve
- **WHEN** a session runs `gh-app pr review 12 --comment --body x` or `gh-app pr review 12 --request-changes --body x`
- **THEN** the guard doesn't deny it
