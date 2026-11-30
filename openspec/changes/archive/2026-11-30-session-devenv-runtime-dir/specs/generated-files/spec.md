# Spec Delta

## ADDED Requirements

### Requirement: The session test can be asked for as a command
`coldlogic-session-shell in-session` SHALL exit 0 inside a session and 1 outside, by the script's one session test, and SHALL print nothing. A program outside the shell's tasks that needs the answer, the `devenv` wrapper (session-runtime-dir) first, SHALL ask it and SHALL hold no copy of the test.

Tested by: `packages/session-shell-test.sh` at build; `packages/devenv-wrapper-test.sh`, which runs the wrapper against that script.

#### Scenario: Inside a session
- **WHEN** `coldlogic-session-shell in-session` runs with `COLDLOGIC_DEVENV_SESSION=1`, or with `CLAUDECODE=1`, and nothing else set
- **THEN** it exits 0 and prints nothing

#### Scenario: Outside a session
- **WHEN** it runs with neither variable set, or with both set and empty
- **THEN** it exits 1 and prints nothing

#### Scenario: The devenv wrapper
- **WHEN** the `devenv` wrapper runs with `CLAUDECODE=1` and no `COLDLOGIC_DEVENV_SESSION`
- **THEN** it treats the call as inside a session, by the script's answer

#### Scenario: The helper can't be run
- **WHEN** the `devenv` wrapper can't run the script, or it exits with any code but 0
- **THEN** the wrapper treats the call as outside a session and starts the real `devenv` unchanged
