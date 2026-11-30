# Spec Delta

## MODIFIED Requirements

### Requirement: A session's own checkout is the one its settings name
Inside a session, the shell SHALL count a checkout as the session's own when `COLDLOGIC_SESSION_ROOT` names it, or when that can't be told: the variable unset, a path unresolvable, or the check failing. Only when the variable names a different checkout SHALL the shell treat the session-only files (the settings link, `.mcp.json`, OpenSpec's skills) as not that session's concern there.

Tested by: `packages/session-shell-test.sh` at build.

#### Scenario: A worktree the session entered
- **WHEN** a session started in the main checkout enters the shell in a worktree made with EnterWorktree or for a subagent with `isolation: worktree`
- **THEN** the shell treats that worktree's settings link, `.mcp.json` and OpenSpec skills as not this session's concern

#### Scenario: The checkout the session started in
- **WHEN** a session enters the shell in the checkout `COLDLOGIC_SESSION_ROOT` names, through any spelling of its path
- **THEN** the shell treats those files as the session's own, and reports them

#### Scenario: A session started in a linked worktree
- **WHEN** a session started in a linked worktree whose settings were generated there enters the shell in that worktree
- **THEN** the shell treats those files as the session's own

#### Scenario: A session without the variable
- **WHEN** a session whose settings predate this variable, or that started with no settings, enters the shell anywhere
- **THEN** the shell treats those files as the session's own, and reports them as before
