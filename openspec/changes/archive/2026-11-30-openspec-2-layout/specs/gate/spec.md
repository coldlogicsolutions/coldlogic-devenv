# Spec Delta

## ADDED Requirements

### Requirement: The gate checks the layout the pinned openspec writes
The gate SHALL run the pinned `openspec`'s `openspec init`, as the shell runs it, in a Nix build, and fail when what it writes isn't the layout the module expects or the prune would not recognise it. No package or shell the module provides SHALL depend on that build, so a project on another `openspec` still builds its shell.

Tested by: the gate itself (step `openspec layout`), and the deliberate-failure run in the change's tasks.

#### Scenario: An upgrade changes the layout
- **WHEN** an update of the pinned nixpkgs brings an `openspec` that writes another layout
- **THEN** the `openspec layout` check fails and the gate exits non-zero

#### Scenario: A project on another openspec
- **WHEN** a project's own nixpkgs has an `openspec` that writes another layout
- **THEN** `devenv build shell` still succeeds there
