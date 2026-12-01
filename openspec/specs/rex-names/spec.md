# rex-names Specification

## Purpose

Names the Rex session a Claude Code session runs in after its project, and the Rex tab after the stage of the work, from hooks that watch what the session runs. The model does nothing for it, and a name the user chose is never replaced (#178).

## Requirements

### Requirement: The Rex session is named after the project
On every session start, the hook SHALL rename the Rex session that holds the session's pane to the directory name of the project's main checkout, where the naming rule (below) allows it. Characters outside letters, digits, `.`, `_` and `-` SHALL become `-`, leading `-` and `.` SHALL be dropped, and the name SHALL be cut to 40 characters. Outside a git checkout it SHALL rename nothing.

Tested by: `packages/rex-names-test.sh` at build; the change's live checks.

#### Scenario: A session started in the main checkout
- **WHEN** a session starts in `/work/widget`, in a Rex session labelled `gentle-marsh`
- **THEN** the Rex session is labelled `widget`

#### Scenario: A session started in a worktree
- **WHEN** a session starts in `/work/widget.worktrees/fix-a` or `/work/widget/.claude/worktrees/agent-1`
- **THEN** the Rex session is labelled `widget`

#### Scenario: Already named
- **WHEN** the Rex session is already labelled `widget`
- **THEN** no rename is run

#### Scenario: Not a checkout
- **WHEN** the session's project directory is not in a git repository
- **THEN** the Rex session keeps its label

#### Scenario: A session with no name to give
- **WHEN** a session starts outside a checkout, or in one whose name has no usable character, and then one for `widget` starts in another tab of the Rex session
- **THEN** the first claims its own tab but not the Rex session, which is labelled `widget` while the first still runs

### Requirement: Starting a workflow agent sets the stage
When a session or one of its subagents starts, through the Agent tool, `coldlogic:researcher`, `coldlogic:planner`, `coldlogic:planner-plus`, `coldlogic:coder` or `coldlogic:coder-plus` (with or without the `coldlogic:` prefix), the tab SHALL be labelled `Research`, `Planning` or `Coding`, followed by a topic when one is known. Any other agent type SHALL change nothing.

Tested by: `packages/rex-names-test.sh` at build; the change's live checks.

#### Scenario: A researcher named for an issue
- **WHEN** the Agent tool starts `coldlogic:researcher` with the name `researcher-178`
- **THEN** the tab is labelled `Research #178`

#### Scenario: A coder on a feature branch
- **WHEN** the Agent tool starts `coldlogic:coder-plus`, with no number in its name, from a directory on branch `feat/rex-names`
- **THEN** the tab is labelled `Coding rex-names`

#### Scenario: Nothing known
- **WHEN** the Agent tool starts `coldlogic:planner` from a directory on `main`, with a name that ends in no number
- **THEN** the tab is labelled `Planning`

#### Scenario: Another agent
- **WHEN** the Agent tool starts `Explore` or `general-purpose`
- **THEN** the tab keeps its label and no `rex` command is run

### Requirement: A code review sets the stage
When the model calls the Skill tool for `code-review` or `code-review:code-review`, or the user types that command, the tab SHALL be labelled `Reviewing`, followed by `#<n>` when the command's arguments hold a pull request number, else by the topic of the current branch when there is one. Pull requests already waiting SHALL stay recorded.

Tested by: `packages/rex-names-test.sh` at build; the change's live checks, for the typed command.

#### Scenario: Called by the model
- **WHEN** the Skill tool is called with `skill` `code-review` on branch `feat/rex-names`
- **THEN** the tab is labelled `Reviewing rex-names`

#### Scenario: Typed by the user with a number
- **WHEN** the user types `/code-review 182`
- **THEN** the tab is labelled `Reviewing #182`

#### Scenario: A number that is an option's value
- **WHEN** the arguments are `high --max-findings 5 182`
- **THEN** the tab is labelled `Reviewing #182`, and with `high --max-findings 5` alone no `#5` is in the label

#### Scenario: Another skill
- **WHEN** the Skill tool is called for `openspec-propose`
- **THEN** the tab keeps its label

### Requirement: The topic comes from an issue number or a branch
A topic SHALL be `#<n>` where the started agent's name ends in `-<n>` (one to six digits), else the current branch's name after its first `/`, cut to 24 characters. `main`, `master`, a branch named `worktree-*`, a detached HEAD and a directory outside a repository SHALL give no topic. No agent description, prompt, PR title or other free text SHALL reach a label.

Tested by: `packages/rex-names-test.sh` at build.

#### Scenario: A harness worktree's own branch
- **WHEN** a stage is set from a directory on branch `worktree-agent-a83a8dd8`
- **THEN** the label is the stage alone

#### Scenario: A description that looks like a label
- **WHEN** the Agent tool's `description` is `Research #999` and its name ends in no number
- **THEN** `#999` is not in the label

### Requirement: Creating a branch sets the topic
After a Bash command that succeeded and holds `git switch` with `-c`, `-C` or `--create`, or `git checkout` with `-b` or `-B`, the topic SHALL become the new branch's name after its first `/`, wherever the command sits in the call. The stage SHALL be that of the subagent that ran it when it is a researcher, planner or coder, else `Coding`. Pull requests recorded as waiting SHALL be forgotten.

Tested by: `packages/rex-names-test.sh` at build; the change's live checks.

#### Scenario: Behind devenv
- **WHEN** a session runs `devenv shell --quiet -- git switch --no-track -c feat/rex-names origin/main`
- **THEN** the tab is labelled `Coding rex-names`

#### Scenario: A planner's branch
- **WHEN** a `coldlogic:planner` subagent runs `git -C /work/widget.worktrees/a switch -c feat/rex-names`
- **THEN** the tab is labelled `Planning rex-names`

#### Scenario: Other spellings
- **WHEN** a session runs `env -C /work/x git checkout -b fix/gate` or `cd /work/x && git switch -c fix/gate`
- **THEN** the tab is labelled `Coding gate`

#### Scenario: A failed switch
- **WHEN** `git switch -c feat/x` exits non-zero
- **THEN** the tab keeps its label

#### Scenario: A switch that creates nothing
- **WHEN** a session runs `git switch main`
- **THEN** the tab keeps its label and no `rex` command is run

### Requirement: An opened pull request shows as waiting
After a successful `gh-app pr create` (or `pr new`), the hook SHALL take the number from the last line of the command's output that is exactly a `https://github.com/<owner>/<repo>/pull/<n>` URL, record it, and label the tab `PR #<n> waiting`. With several recorded it SHALL list up to three, oldest first, as `PRs #<a> #<b> waiting`, then `+<k>` for the rest. Output with no such line SHALL change nothing.

Tested by: `packages/rex-names-test.sh` at build; the change's live checks.

#### Scenario: One pull request
- **WHEN** `devenv shell --quiet -- gh-app pr create --title t --body-file b` succeeds and prints `https://github.com/example-org/widget/pull/182`
- **THEN** the tab is labelled `PR #182 waiting`

#### Scenario: A second one
- **WHEN** another `gh-app pr create` then prints a URL ending `/pull/185`
- **THEN** the tab is labelled `PRs #182 #185 waiting`

#### Scenario: A dry run
- **WHEN** `gh-app pr create --dry-run` succeeds and prints text with no line that is a pull request URL
- **THEN** the tab keeps its label

#### Scenario: A URL inside other text
- **WHEN** the output has a line `see https://github.com/example-org/widget/pull/9 for details`
- **THEN** no pull request is recorded

### Requirement: Waiting pull requests give way to new work and return after a review
Starting a researcher, planner or coder, or creating a branch, SHALL forget the waiting pull requests. A successful `gh-app pr view` whose output gives the state `MERGED` or `CLOSED` SHALL forget that pull request: the one numbered in the command, else the only one recorded. When the session's turn ends with pull requests still recorded, the tab SHALL show them as waiting again. No hook SHALL contact GitHub.

Tested by: `packages/rex-names-test.sh` at build.

#### Scenario: A review of a waiting pull request
- **WHEN** `PR #182 waiting` is shown, a code review labels the tab `Reviewing #182`, and the turn ends
- **THEN** the tab is labelled `PR #182 waiting` again

#### Scenario: Seen merged
- **WHEN** #182 and #185 are waiting and `gh-app pr view 182 --json state` prints `{"state":"MERGED"}`
- **THEN** the tab is labelled `PR #185 waiting`

#### Scenario: The last one merged
- **WHEN** only #182 is waiting and `gh-app pr view 182` prints a line `state:` followed by `MERGED`
- **THEN** nothing is recorded as waiting, and the label stays until the next stage replaces it

#### Scenario: Merged and never looked at
- **WHEN** #182 is merged on GitHub and the session runs nothing that says so
- **THEN** the tab still says `PR #182 waiting`

### Requirement: A name the hooks did not set is never replaced
The hook SHALL rename a tab or a Rex session only when its current label, read from Rex just before the rename, is exactly the label these hooks last set on it or is Rex's default. A tab's default is `Window ` and the last eight characters of its ID. A Rex session's is two lower-case words joined by `-`, and counts only until the hooks first name that Rex session. The Claude session's own name SHALL never be set.

Tested by: `packages/rex-names-test.sh` at build; the change's live checks.

#### Scenario: A Rex session renamed back
- **WHEN** the hooks renamed `side-quest` to `widget`, the user renames it `side-quest` again, and a session starts
- **THEN** the Rex session is still labelled `side-quest`

#### Scenario: A tab the user named before the session started
- **WHEN** a tab is labelled `billing spike` and a session in it starts a researcher
- **THEN** the tab is still labelled `billing spike`, and no rename is run

#### Scenario: A tab the user renames mid-session
- **WHEN** the hooks set `Coding rex-names`, the user renames the tab `do not touch`, and the session then opens a pull request
- **THEN** the tab is still labelled `do not touch`

#### Scenario: A Rex session the user named
- **WHEN** a session for project `widget` starts in a Rex session labelled `Client work`
- **THEN** the Rex session is still labelled `Client work`

#### Scenario: The user gives the default back
- **WHEN** the user renames the tab to `Window e1c63c2c`, its default, and the session then creates a branch
- **THEN** the tab is renamed again

#### Scenario: The Claude session's name
- **WHEN** any hook of this capability runs
- **THEN** it prints no `sessionTitle` and the name set with `/rename` is unchanged

### Requirement: One Claude session names a tab at a time
A tab, and separately a Rex session, SHALL be claimed at session start by the first Claude session to start there, and only its events (its subagents' included) SHALL rename it. A claim SHALL end when that session ends or its process is gone, and pass on when a session with source `clear` or `resume` starts in that same process. Any other session that finds a live claim SHALL rename nothing.

Tested by: `packages/rex-names-test.sh` at build; the change's live checks.

#### Scenario: A subagent's command
- **WHEN** a subagent of the claimant, whose events carry an `agent_id`, runs `git switch -c feat/x`
- **THEN** the tab is labelled as for the claimant's own command

#### Scenario: A background fork
- **WHEN** a second Claude session with the same `REX_BLOCK` starts while the claimant runs, and starts a coder
- **THEN** the tab keeps the label the claimant's events gave it

#### Scenario: A second pane in the tab
- **WHEN** a Claude session starts in another pane of a tab a live session has claimed
- **THEN** its events rename nothing

#### Scenario: Two projects in one Rex session
- **WHEN** a session for `widget` named the Rex session and a session for `gadget` starts in another tab of it
- **THEN** the Rex session is still labelled `widget`, and `gadget`'s session still names its own tab

#### Scenario: The claimant has ended
- **WHEN** the claimant's session ends, or its process was killed, and a new session starts in the same tab
- **THEN** the new session claims the tab and may replace the label the old one set

#### Scenario: Clear
- **WHEN** the claimant runs `/clear`, which ends its session and starts another in the same process
- **THEN** the new session holds the claim

#### Scenario: A session end that was cut off
- **WHEN** the claimant's end was never recorded, and a session with source `clear` or `resume` starts in the claimant's process
- **THEN** it holds the claim, with the stage, topic and waiting pull requests kept; one with another source, or in another process, gets no claim

### Requirement: A new session doesn't take over another's work
A session that starts new (source `startup` or `fork`) and claims what an ended session left, or any session that claims from a process that is gone, SHALL keep only the label: the old stage, topic and waiting pull requests SHALL be forgotten. After `/clear`, a resume or a compaction they SHALL be kept.

Tested by: `packages/rex-names-test.sh` at build.

#### Scenario: The same work, cleared or resumed
- **WHEN** a session ends with `PR #182 waiting`, one with source `clear` or `resume` starts in the tab, a review labels it, and the turn ends
- **THEN** the tab is labelled `PR #182 waiting` again

#### Scenario: A new session after one that left a pull request waiting
- **WHEN** a session ends with `PR #182 waiting`, a new one (source `startup`) starts in the tab, and its first turn ends
- **THEN** no rename is run, no pull request is recorded as waiting, and the new session's next stage replaces the label

#### Scenario: A fork of a session that has not ended
- **WHEN** a session with source `fork` starts in the tab while the claimant's process lives
- **THEN** it gets no claim, and nothing recorded for the claimant changes

### Requirement: Only the session's own tab is renamed
Before a rename the hook SHALL ask Rex where it is and continue only when the answer's block is exactly `REX_BLOCK` and Rex lists that block in the tab. Targets SHALL be the full IDs from that answer, never text from the hook's input. The only `rex` commands run SHALL be `whoami`, `session inspect`, `session rename` and `window rename`, each with `--autostart=false` and a 2-second `--timeout`.

Tested by: `packages/rex-names-test.sh` at build, which records every `rex` invocation.

#### Scenario: Rex describes another pane
- **WHEN** `rex whoami` answers with a `block_id` that differs from `REX_BLOCK`
- **THEN** nothing is renamed and no state is written

#### Scenario: The arguments of a rename
- **WHEN** the hook renames a tab
- **THEN** `rex` is run with exactly `--autostart=false --timeout 2s window rename -- <window_id> <label>`, each a separate argument

#### Scenario: An ID in the input
- **WHEN** the hook's input or a command's text holds a `window:` or `session:` ID
- **THEN** it is never used as a target

### Requirement: A label is built from fixed words and a small alphabet
Every label SHALL be one of the fixed forms above: a stage word, then at most a topic. A topic SHALL hold only letters, digits, `.`, `_` and `-`, with any other character of a branch name turned into `-`, SHALL not start with `-` or `.`, and SHALL be dropped when nothing is left. A label SHALL be at most 40 characters, SHALL never start with `-`, and SHALL reach `rex` as one argument, never through `eval` or a string a shell parses.

Tested by: `packages/rex-names-test.sh` at build.

#### Scenario: A hostile branch name
- **WHEN** a command holds `git switch -c 'feat/$(reboot);--help'`
- **THEN** no label holds `$`, `(`, `;` or a space from it, and nothing from it is run

#### Scenario: Control and non-ASCII characters
- **WHEN** a branch is named with an escape sequence, a right-to-left override or an emoji
- **THEN** those characters are not in the label

#### Scenario: A long branch name
- **WHEN** a branch's name after its first `/` has 80 characters
- **THEN** the label is `Coding ` and its first 24 characters

### Requirement: The hooks are silent and hold nothing up
Every hook of this capability SHALL exit 0, SHALL print nothing on stdout or stderr, and SHALL add nothing to the session's context. All but the one at session end SHALL run in the background, so no tool call, prompt or session start waits for them, and SHALL end within 15 seconds whatever `rex` or `git` do. The one at session end SHALL run no `rex` or `git` command.

Tested by: `packages/rex-names-test.sh` at build; an evaluation check of the generated settings.

#### Scenario: Not in Rex
- **WHEN** `REX_BLOCK` is unset, empty or not a block ID
- **THEN** the hook exits 0 without reading its input or running anything

#### Scenario: No rex
- **WHEN** `REX_BLOCK` is set and no `rex` is on `PATH`
- **THEN** the hook exits 0 with no output

#### Scenario: Rex hangs, fails or answers nonsense
- **WHEN** `rex` sleeps, exits non-zero, or prints text that isn't the JSON expected (an older or newer version's, say)
- **THEN** the hook exits 0 with no output, renames nothing, and is done within 15 seconds

#### Scenario: Malformed input
- **WHEN** the hook's input is empty, isn't JSON, or lacks the fields it reads
- **THEN** the hook exits 0 with no output and runs no `rex` command

#### Scenario: Most commands
- **WHEN** a Bash command holds neither `git` with `switch` or `checkout` nor `gh-app`
- **THEN** the hook exits without running `jq`, `git` or `rex`

#### Scenario: Turned off
- **WHEN** the session's environment has `COLDLOGIC_REX_NAMES=0`
- **THEN** every hook exits 0 at once

### Requirement: What the hooks remember is private and bounded
The hooks SHALL keep their state in `<state home>/coldlogic/rex`, made with mode 0700, outside every path the module lets the sandbox write. A state file SHALL be used only when it is a regular file of the user's and not a link, SHALL be replaced atomically, and SHALL hold no host, account or network name. Concurrent hooks SHALL change it one at a time. Files unchanged for 30 days SHALL be removed at session start.

Tested by: `packages/rex-names-test.sh` at build.

#### Scenario: Three agents started in one message
- **WHEN** three hooks for three Agent calls run at the same moment
- **THEN** the tab's label and the recorded label agree afterwards, so the next event can still rename the tab

#### Scenario: A link in place of a state file
- **WHEN** a tab's state file is a symbolic link
- **THEN** it is neither read nor written through, and the tab is not renamed

#### Scenario: A corrupt state file
- **WHEN** a state file isn't the JSON expected
- **THEN** it counts as no record: a default label can still be renamed, any other is left alone

#### Scenario: An old tab
- **WHEN** a state file was last written 31 days ago
- **THEN** the next session start removes it

### Requirement: The hooks belong to the developer profile and stay in the background
Only the developer profile SHALL add the package and its hooks; `ci` and `build` SHALL have neither. The hooks SHALL join the module's and a project's own under the same events, removing none. Evaluation of the developer shell SHALL fail when one of them, other than the one at session end, is not marked to run in the background.

Tested by: an evaluation check, in the gate's builds; the deliberate-failure run in the change's tasks.

#### Scenario: A project with its own hooks
- **WHEN** a project defines its own `SessionStart` and `PostToolUse` hooks
- **THEN** the generated settings hold the project's, the module's others and this capability's

#### Scenario: A hook made synchronous
- **WHEN** a change drops `async` from the hook on Bash calls
- **THEN** the shell's evaluation fails with a message naming #178, and the gate exits non-zero

#### Scenario: The ci profile
- **WHEN** a fixture's `ci` shell is built
- **THEN** it holds no `coldlogic-rex-names` and no settings with its hooks
