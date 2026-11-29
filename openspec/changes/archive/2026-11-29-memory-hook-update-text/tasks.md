# Tasks

Run every command through `devenv shell --quiet -- <cmd>`, one per Bash call, unpiped. Edit files with the Edit and Write tools only. "The hook's tests" below is `devenv shell --quiet -- bash packages/memory-recall-test.sh packages/memory-recall.sh`.

## 1. The reserve test

- [x] 1.1 In `packages/memory-recall-test.sh`, add after the `section_is()` line:

  ```bash
  # rest <tag...>: the code points in $out outside those tags' sections.
  rest() {
    local left t
    left="$(chars)"
    for t in "$@"; do left=$((left - $(section "$t" | jq -Rs length))); done
    echo "$left"
  }
  ```

  In the largest case's loop (`for flag in "" --auto-memory-off`), add after the "org section within 2,000" check:

  ```bash
    rest="$(rest "$LP" "$LU" "$O")"
    check "... the rest within 2,000 ($rest)" [ "$rest" -le 2000 ]
  ```

  Verify that the hook's tests pass and print `the rest within 2,000 (1565)`, then `(1474)`.

## 2. The text

- [x] 2.1 In `packages/memory-recall-test.sh`, add beside `OPEN_ON`:

  ```bash
  UPDATE="Read memory_store's result: if refused, nothing was saved. Plain memory_update changes only metadata and tags; to change text, pass versioned: true, updates.content, updates.reason, no updates.tags (the scope tag stays) and the full content_hash from memory_search or memory_list. Don't pass restore_deleted unless the user asks for a deleted memory back, nor conversation_id to get past a refusal."
  ```

  and beside `lacks()`:

  ```bash
  # The lines of $out that name an option the text must not recommend.
  discouraged() { printf '%s\n' "$out" | grep -E 'restore_deleted|conversation_id'; }
  ```

  In the section "The recall text says when and how to save", add these two checks once after the `--auto-memory-off` run's checks (before the second `run`) and once after the "what to save" check:

  ```bash
  check "... how to update a memory" line "$UPDATE"
  check "... the options to avoid, named in that line only" [ "$(discouraged)" = "$UPDATE" ]
  ```

  Verify that the hook's tests fail on exactly these four checks (`4 failed`).
- [x] 2.2 In `packages/memory-recall.sh`, add this line between the `echo "Save with memory_store ..."` line and the `echo "Write the first line ..."` line, changing neither:

  ```bash
  echo "Read memory_store's result: if refused, nothing was saved. Plain memory_update changes only metadata and tags; to change text, pass versioned: true, updates.content, updates.reason, no updates.tags (the scope tag stays) and the full content_hash from memory_search or memory_list. Don't pass restore_deleted unless the user asks for a deleted memory back, nor conversation_id to get past a refusal."
  ```

  Copy it exactly. Verify that the hook's tests pass and print `the rest within 2,000 (1964)`, then `(1873)`. If a number differs, the text isn't exact: compare it with this task.
- [x] 2.3 In `README.md`, in the `SessionStart` hook's bullet, change "prints when and how to save a memory" to "prints when and how to save or update a memory". Verify by reading the bullet back.

## 3. The reserve test fails when it should

- [x] 3.1 Temporarily add, right after the line from 2.2, an `echo` of 200 `x` characters as literal text (`echo "xxx...x"`). Run the hook's tests and verify they end with `2 failed`, that both failures are `... the rest within 2,000`, with 2165 and 2074, and that both `largest case ...: within 9,000 characters` checks still pass. Then remove the line with Edit, and verify that the hook's tests pass with 1964 and 1873 again.

## 4. Gate

- [x] 4.1 Run `devenv shell --quiet -- openspec validate memory-hook-update-text --strict` and verify it reports the change valid.
- [x] 4.2 Run `devenv shell --quiet -- scripts/check.sh` and verify that the summary ends with `check: all passed`.

## Workflow follow-up

- Archive the change on the feature branch as the last commit before the PR merges.
