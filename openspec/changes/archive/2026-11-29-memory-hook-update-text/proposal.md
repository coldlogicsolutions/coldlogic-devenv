# Proposal

## Why

The recall hook tells sessions to update an existing memory but not how (#153). The store can refuse a `memory_store`, and a plain `memory_update` doesn't change a memory's text, so a session can believe it saved a correction that was lost. Once auto memory is off, the store is the only memory, and the old text then stays in every session.

## What Changes

- The recall text gains one line: read `memory_store`'s result, since a refusal saved nothing; how to change a memory's text with a versioned `memory_update`; and not to pass `restore_deleted` (unless the user asks for a deleted memory back) or `conversation_id` (to get past a refusal).
- Tests pin that line with auto memory on and off, and check that everything outside the three scopes' sections is at most 2,000 characters in the largest case. Today no test checks that reserve: the 9,000 check would pass with it overrun.
- The README's description of the hook says "save or update".

Not changed: permission rules, the store's server, its duplicate check, the other lines of the recall text, and the one-scope-tag rule (already in the text).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `shared-memory`: a new requirement for the text on updating, and the 2,000-character reserve added to "Recall output stays under the context cap".

## Impact

- `packages/memory-recall.sh`, `packages/memory-recall-test.sh`, `README.md`.
- Checked in this worktree: in the largest case the output outside the sections is 1,565 characters with auto memory on and 1,474 with it off. The new line is 399 characters with its newline, giving 1,964 and 1,873.
- Taken from the issue and the research, not re-checked here: how the store behaves (mcp-memory-service 12.11.0), that is, the refusals, what plain and versioned updates change, and that the scope tag carries over when `updates.tags` is left out.
