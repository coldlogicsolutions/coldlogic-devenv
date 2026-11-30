# Spec Delta

## ADDED Requirements

### Requirement: The sandbox lets a session's devenv keep its runtime dirs in the devenv cache
The sandbox's write list SHALL cover `<home>/.cache/devenv/run`, where a session's `devenv` keeps its runtime dirs (session-runtime-dir), so a session SHALL need no `/tmp` or `/run/user/<uid>` write access for them. The generated Claude Code settings SHALL NOT set `XDG_RUNTIME_DIR` (#163).

Tested by: the gate's `runtime dir` steps, for what devenv receives; the change's live verification, for the sandbox.

#### Scenario: Generated settings carry no runtime dir
- **WHEN** the shell is entered and the settings are generated
- **THEN** `.env` in `.claude/settings.json` has no `XDG_RUNTIME_DIR`

#### Scenario: A new agent worktree's runtime dir
- **WHEN** a session runs `devenv shell --quiet -- true` for the first time in a new `<main checkout>.worktrees/agent-x`
- **THEN** devenv creates `<home>/.cache/devenv/run/devenv-<hash>` and the command doesn't fail on the sandbox

#### Scenario: The sandbox allows the base
- **WHEN** the settings are generated
- **THEN** `sandbox.filesystem.allowWrite` holds `~/.cache/devenv`, which covers the base and every runtime dir under it

#### Scenario: What a session's command sees
- **WHEN** a session on Linux runs `printenv XDG_RUNTIME_DIR` from its Bash tool, with or without `devenv shell --quiet --` in front
- **THEN** it prints the login session's own value, such as `/run/user/1000`

## REMOVED Requirements

### Requirement: Sessions keep devenv's runtime dirs in the devenv cache
**Reason**: It required the generated settings to set `XDG_RUNTIME_DIR`, and its only checkable scenario read that settings value. Claude Code drops that variable from a settings file's `env`, so the value never reached a command and the requirement held while every new worktree's shell failed (#163). A value for the whole session would also hide the user bus and Rex's socket from every command.
**Migration**: The runtime dirs stay under `<home>/.cache/devenv/run`. The `devenv` wrapper sets the variable for devenv alone (session-runtime-dir), and the requirement added above keeps the sandbox side. Nothing for a project to change beyond `devenv update coldlogic-devenv` and restarting its sessions.
