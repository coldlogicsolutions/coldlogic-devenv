# Spec Delta

## ADDED Requirements

### Requirement: The recall text says how to update a memory
The recall text SHALL say to read `memory_store`'s result, as a refusal saved nothing, and how to change a memory's text with a versioned `memory_update` that leaves its scope tag alone. It SHALL NOT recommend `conversation_id` or `restore_deleted`.

Tested by: `packages/memory-recall-test.sh` at build.

#### Scenario: A refused store
- **WHEN** a session starts, with built-in auto memory off or on
- **THEN** the text says to read `memory_store`'s result, and that if it was refused, nothing was saved

#### Scenario: Changing a memory's text
- **WHEN** a session starts, with built-in auto memory off or on
- **THEN** the text says a plain `memory_update` changes only metadata and tags, and that changing the text takes `versioned: true`, `updates.content`, `updates.reason`, no `updates.tags`, and the full `content_hash` from `memory_search` or `memory_list`

#### Scenario: Options not to use
- **WHEN** a session starts, with built-in auto memory off or on
- **THEN** one line of the text says not to pass `restore_deleted` unless the user asks for a deleted memory back, nor `conversation_id` to get past a refusal, and no other line names either

## MODIFIED Requirements

### Requirement: Recall output stays under the context cap
The hook's whole output SHALL be at most 9,000 characters. Each scope SHALL have a fixed share of it (project 4,000, user 1,000, organisation 2,000 characters), and the rest of the output, with every scope shown, SHALL fit in the remaining 2,000. When a scope has more than fits, or more than the store returned, the hook SHALL print how many are not shown and the tag to search by.

Tested by: `packages/memory-recall-test.sh` at build.

#### Scenario: More memories than fit
- **WHEN** the project scope holds 300 memories with 200-character first lines
- **THEN** the output is at most 9,000 characters, the project section is at most 4,000, the newest are the ones shown, and a line gives the number not shown and `scope:project:<owner>/<repo>`

#### Scenario: A full project scope doesn't starve the others
- **WHEN** the project scope fills its share and the organisation scope holds 3 memories
- **THEN** all 3 organisation memories are shown

#### Scenario: The text's reserve with the longest tags
- **WHEN** the owner and the login are 39 characters, the repository name is 100, every scope is full, and built-in auto memory is off or on
- **THEN** the output without its three scopes' sections is at most 2,000 characters
