# Spec Delta

## ADDED Requirements

### Requirement: The gate fails a settings link target directly in the store
The gate's shell and fixture `developer` builds SHALL fail when the Claude Code settings link, in symlink mode, would target anything but the module's own file, and when that file is itself a link or differs from the generated settings. The check SHALL be of the evaluated target and the built directory, not of a link on disk, since a session's checkout may have no settings link.

Tested by: the deliberate-failure runs in the change's tasks.

#### Scenario: The override is lost
- **WHEN** a change makes the settings link target the generator's output, a file directly in the store
- **THEN** the shell's evaluation fails with a message naming the settings path and #157, and the gate exits non-zero

#### Scenario: The directory holds a link
- **WHEN** a change makes the directory's `settings.json` a symlink to a file directly in the store
- **THEN** the directory's build fails, so the shell build fails and the gate exits non-zero

#### Scenario: A fresh worktree in a session
- **WHEN** the gate runs in a worktree that has no `.claude/settings.json`
- **THEN** both checks still run, as they read no file in the checkout
