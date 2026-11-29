# Spec Delta

## ADDED Requirements

### Requirement: The settings link targets a file in a store directory of its own
Where the project has `claude.code` enabled, the Claude Code settings link, in symlink mode, SHALL resolve to a regular file that is the only entry of a Nix store directory of its own, never to a file directly in the store, so Claude Code lists and watches one entry (#157). Its content SHALL be the settings devenv generates, every merged key included.

Tested by: a Nix assertion and a check in the directory's build, in the gate's shell builds; the session start manually.

#### Scenario: Where the link resolves
- **WHEN** a developer enters the shell from a terminal and resolves `.claude/settings.json`
- **THEN** the result is a regular file named `settings.json` whose parent is a directory in the store holding nothing else, and that parent is not the store directory itself

#### Scenario: A project's own settings keys
- **WHEN** a project's `devenv.nix` adds a key under `files."${config.claude.code.settingsPath}".json`
- **THEN** the linked file holds that key beside the module's

#### Scenario: A settings path of the project's own
- **WHEN** a project sets `claude.code.settingsPath` to another path
- **THEN** the link at that path resolves the same way, to a file in a store directory of its own

#### Scenario: A session starts on the new link
- **WHEN** a developer starts `claude` from a terminal in a checkout whose settings link was refreshed after this change
- **THEN** the session loads the module's settings, so the guard hook runs on its tool calls
