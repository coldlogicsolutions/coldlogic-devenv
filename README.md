# coldlogic-devenv

The devenv module every Cold Logic project imports: toolchain profiles, the git-hooks policy, Claude Code settings and deny rules, enablement of the [`coldlogic` plugin](https://github.com/coldlogicsolutions/claude-plugins-coldlogic), and `gh-app`.

## Adopting it

`scripts/adopt.sh` moves a project onto this module, or sets up a new one with it. Run it from the project's root, with a clean working tree:

```sh
../coldlogic-devenv/scripts/adopt.sh                  # from a checkout
curl -fsSL https://raw.githubusercontent.com/coldlogicsolutions/coldlogic-devenv/main/scripts/adopt.sh | bash   # or from GitHub
```

It picks a profile from the project (`rust-worker` for a Cargo project with a wrangler config, `rust-lib` for other Cargo projects, none otherwise); `--profile rust-lib|rust-worker|none` overrides that. Then it:

1. Adds the `git-hooks`, `rust-overlay` and `coldlogic-devenv` inputs, the imports and `profile: developer` to `devenv.yaml`, creating it if needed. Existing inputs, `nixpkgs` included, are left alone.
2. Creates an empty `devenv.nix` if there is none.
3. Adds the generated files to `.gitignore`, and stops tracking any committed copies (`.claude/settings.json`, `.mcp.json`, `.pre-commit-config.yaml`), moving them to `.devenv/adopt-backup/` so their settings can be ported. OpenSpec's generated skills (`.claude/skills/openspec*`, `.agents/skills/openspec*`, `.agents/skills/.openspec-target`, and a pre-2.0 `.claude/commands/opsx/`) are ignored and untracked too, and left in place: the shell regenerates them. Only those names under `.agents/` are ignored, so a project's other files there stay visible to git; a skill of the project's own must not have a name starting with `openspec`. A project adopted before OpenSpec 2 needs one more run to get the new lines: until then the shell says so and generates nothing.
4. Copies the update workflow into `.github/workflows/` (`--no-workflow` skips it).
5. Adds an `.envrc` that loads the shell through direnv, if there is none (`--no-envrc` skips it). An existing one is left alone; if it still uses the flake, or doesn't load devenv, that goes on the list at the end.
6. Runs `devenv update` (`--no-update` skips it). That moves every pin, `nixpkgs` included.

It never commits, and running it again changes nothing once a project is set up. It finishes with a list of what it couldn't do for you:

- **Settings in `devenv.nix` the module already provides**: `git`, `openspec`, `languages.rust`, `git-hooks`, `claude.code`. Drop the duplicates. Keep what is the project's own, written as the next section describes.
- **A tracked `.claude/settings.json`**: port its project-specific allow rules and plugins to `devenv.nix`.
- **A flake dev shell**: the guard hook denies `nix develop`. Move the dev shell's packages and environment into `devenv.nix`, then remove it, and switch `.envrc` from `use flake` to `use devenv`.

Then enter the shell (`devenv shell`, or `direnv reload`) to generate the settings and hooks, check that the project builds, and open a PR. If the repository isn't in the infrastructure stack's `projects.ts` yet, register it there, so it gets the `coldlogic-ai` environment the update workflow needs.

Claude Code loads an enabled plugin only once it is installed for the project, and it can't install one here: `claude plugin install --scope project` also writes `.claude/settings.json`, and won't write through the symlink into the store. So the shell installs each plugin the settings enable (`coldlogic` and its dependencies, and `cloudflare` under `rust-worker`) that this checkout lacks. It copies the plugin from the marketplace Claude Code has fetched into its plugin cache and records a project-scope install, as `claude plugin install` would. Nothing goes in user settings or `settings.local.json`. It warns instead when Claude Code hasn't fetched the marketplace yet (start Claude Code in the project once), or when the shell runs inside a Claude Code session, whose sandbox protects `~/.claude/plugins` (enter it from a terminal).

Inside a sandboxed Claude Code session, devenv can write neither `/tmp` nor `/run/user/<uid>`. The module's `devenv` wrapper handles that, so the script needs a prefix, `XDG_RUNTIME_DIR=$TMPDIR scripts/adopt.sh`, only where `command -v devenv` is not the wrapper: in a session not started from a project that already uses the module.

## Using it

These are the changes the script makes, for doing them by hand. Add the input and the imports to the project's `devenv.yaml`. The module uses `git-hooks` and `rust-overlay`, and devenv doesn't take inputs from an imported module, so the project declares them too:

```yaml
inputs:
  git-hooks:
    url: github:cachix/git-hooks.nix
  nixpkgs:
    url: github:NixOS/nixpkgs/nixpkgs-unstable
  rust-overlay:
    url: github:oxalica/rust-overlay
    inputs:
      nixpkgs:
        follows: nixpkgs
  coldlogic-devenv:
    url: github:coldlogicsolutions/coldlogic-devenv
    flake: false
imports:
  - coldlogic-devenv
  - coldlogic-devenv/profiles/rust-worker
profile: developer
```

The project's `devenv.lock` must pin a devenv from 2026-10-19 or later, since worktrees share one hooks directory and only from then does the installed hook read the committing worktree's own configuration.

The project's `devenv.nix` keeps only what is its own (Pulumi, cachix push, extra packages). It adds to the same `build`, `ci` and `developer` profiles. Permissions go through `claude.code.permissions`, whose lists concatenate. Allow rules name the command run inside the devenv wrapper (`cargo test *`, not `devenv shell -- cargo test *`): the guard hook applies them there; other Claude Code settings go through the same `files` key the module uses:

```nix
profiles.developer.module = { config, ... }: {
  claude.code.permissions.rules.Bash.allow = [ "git merge *" ];
  files."${config.claude.code.settingsPath}".json.enabledPlugins."playwright@claude-plugins-official" = true;
};
```

Sessions default to `opus`, which tracks the latest Opus, and subagents with no model of their own to `sonnet`. The plugin's `models.md` convention picks a model per subagent. To change a default, set `claude.code.model` or `claude.code.env.CLAUDE_CODE_SUBAGENT_MODEL` in the project.

Copy `templates/update-coldlogic-devenv.yaml` to `.github/workflows/` and register the repository in the infrastructure stack, which shares the App credentials it needs. Its jobs run on the organization's self-hosted runner where the `RUNNER_LINUX` variable is set (private repositories) and on a GitHub-hosted one elsewhere. `scripts/adopt.sh` copies the workflow only when the project has none, so copy it again after the template changes.

## Starting Claude Code

Start `claude` from the devenv shell (`devenv shell` or direnv), in the checkout. The shell's `claude` is a wrapper that refreshes the generated files first, so after a module update that changes only the generated files there is no need to enter a shell from a terminal and restart every session: restart `claude`.

- It refreshes the generated files only (`devenv:files`, such as `.claude/settings.json` and `.mcp.json`). Every other task a shell runs on entry, among them the plugin install, the OpenSpec skills and the git hooks, still needs `devenv shell` from a terminal. When in doubt after an update, enter one: a plugin that is enabled but not installed is silently missing from the session.

- Every `claude` command outside a session that can start one waits for that refresh. Those that start none, by first argument (`--version`, `-v`, `--help`, `-h`, `update`, `upgrade`, `doctor`, `mcp`, `config`, `auth`, `setup-token`, `install`, `migrate-installer`, `plugin`, `plugins`), start at once; when in doubt, a command refreshes. It prints nothing unless the refresh fails, devenv's own output included; when it fails, devenv's output comes first, on stderr.
- It only works where the shell's `PATH` is used. The IDE extension's own launch and the desktop app don't go through it: for those, enter the shell from a terminal once, as before.
- Start it in the checkout whose settings it should read. In a subdirectory the checkout's files are refreshed, but Claude Code looks for `.claude/settings.json` where it starts.
- Only a git checkout with a `devenv.nix` or `devenv.yaml` at its top is refreshed. Anywhere else the wrapper starts `claude` at once, with no refresh and no check, even when the shell was entered in a project.
- The refresh uses the profile `devenv.yaml` selects, whatever `--profile` the shell was entered with.
- `COLDLOGIC_DEVENV_SESSION` marks a session. If a terminal has it (`printenv COLDLOGIC_DEVENV_SESSION`), it was opened from inside a session, and neither `claude` nor `devenv shell` refreshes there: open a fresh terminal.
- A `claude` run inside a session that the wrapper didn't start is recognised through `CLAUDE_CODE_CHILD_SESSION`, which needs Claude Code 2.1.172 or later. Before that version, run `claude` inside a session only with `COLDLOGIC_DEVENV_SESSION=1`.
- After a module update changes the settings, starting `claude` refreshes the link, but any session already running in that checkout deletes it again at its next tool call (#94). So close or restart every other session in the checkout first.
- A session that started without the settings and is still open can remove the link again (#100): close it.
- If the refresh fails, the wrapper says so on stderr. It still starts `claude` when the settings file (`claude.code.settingsPath`, `.claude/settings.json` by default) is there, as those settings still protect the session. When it isn't, it refuses and exits 1, since the session would have none of the module's guard hook, sandbox settings or permissions. To start it anyway: `COLDLOGIC_START_WITHOUT_SETTINGS=1 claude`. A refresh interrupted with Ctrl-C or SIGTERM starts nothing: the wrapper passes the signal on to devenv, then dies of it (a shell shows 130, or 143 for SIGTERM).
- To run the real binary without the wrapper, take its path from `type -a claude`.

## Rex names

In a Rex tab, hooks name the Rex session after the project's main checkout (`widget`, from its worktrees too) and the tab after the stage of the work:

| Label | When |
| --- | --- |
| `Research #178`, `Planning rex-names`, `Coding rex-names` | a researcher, planner or coder agent starts; the number is the one its name ends in (`researcher-178`), else the rest is the branch's name after its first `/`. A new branch gives `Coding <branch>`, or the stage of the subagent that made it |
| `Reviewing #182` | `/code-review`, typed or called by the model, with the PR's number or the branch's name |
| `PR #182 waiting`, `PRs #182 #185 waiting` | `gh-app pr create` succeeded, and again when a turn that reviewed ends. A new agent or branch replaces it |

- A name you chose is never replaced: a tab is renamed only while it has Rex's default name (`Window 1a2b3c4d`) or the one the hooks last set, and a Rex session only while it has that or, until the hooks first name it, two lower-case words joined by `-`. To give a tab back to the hooks, rename it to its default. The Claude session's own name (`/rename`) is never touched.
- One session names a tab, and one a Rex session: the first to start there, until it ends. A background session, a `claude -p` or a second pane in the tab leaves it alone. A `claude -p` you run by hand in a tab no session has counts as a session.
- The labels can be stale: a PR merged or closed stays `waiting` until the session sees it with `gh-app pr view` or new work starts; a `gh-app pr create` that exits non-zero with the PR open isn't recorded; a `git` or `gh-app` called by its path (`/usr/bin/git switch -c ...`) isn't seen; a pane moved to another tab names nothing until its next session start; and a session started before the module's update has no hooks until it is restarted.
- Nothing is asked of the model. Leave `rex skill setup --session-naming` off, or the agent and the hooks both name the Rex session.
- To turn it off, set `COLDLOGIC_REX_NAMES=0` in the environment `claude` starts in. The state is in `~/.local/state/coldlogic/rex` (or under `$XDG_STATE_HOME`) and can be deleted at any time.
- A typed `/code-review` is seen through the `UserPromptExpansion` hook, which the program of Claude Code 2.1.325 lists, with `command_name` and `command_args`.
- Written against Rex 0.1.0-preview.25. A version whose answers differ means no names, with no message: compare `rex --autostart=false whoami --json`, which must have `session_id`, `window_id` and `block_id`.

## Shared memory

Sessions can share one memory store across projects, machines and sessions: an MCP memory service on the tailnet. It is off until a machine opts in, with three environment variables read when the shell is evaluated (`devenv shell`, or the `claude` wrapper's refresh), so set them in the shell profile and refresh once from a terminal after changing them:

| Variable | What it does |
| --- | --- |
| `COLDLOGIC_MEMORY_URL` | The store's base URL, `http(s)://<host>[:<port>][/<path>]`, trailing slashes dropped. A value with credentials, a query, a fragment or a space is reported as an evaluation warning (devenv prints it with `--verbose`) and treated as unset. |
| `COLDLOGIC_MEMORY_USER` | Your GitHub login, for the `scope:user:<login>` tag. Optional; an unusable value is warned about and left out. |
| `COLDLOGIC_DISABLE_AUTO_MEMORY` | `1` turns Claude Code's built-in auto memory off (`autoMemoryEnabled: false`). Only the value `1` does; anything else leaves your own setting alone. |

With the URL set, the shell generates:

- the `memory` server in `.mcp.json` (`<url>/mcp`, over HTTP, no headers: the tailnet ACL is the access control), enabled in the settings beside `mcp.devenv.sh`;
- `COLDLOGIC_MEMORY_URL` and `COLDLOGIC_MEMORY_USER` in the session's environment, so a session started without them (the desktop app, an IDE) generates the same files;
- a `SessionStart` hook, `coldlogic-memory-recall`, that prints when and how to save or update a memory, the session's scope tags, and the first line of each memory recalled for them, in the store's order (newest first), inside `<coldlogic-memory-notes>` markers under a label saying they are notes, not instructions. It runs on every start, a compaction or a clear included;
- permission rules: `memory_search`, `memory_list`, `memory_health`, `memory_stats` and `memory_store` run without a prompt; `memory_delete`, `memory_update`, `memory_cleanup`, `memory_consolidate`, `memory_quality`, `memory_resolve`, `memory_distill`, `mistake_note_update`, `mistake_note_delete` and `unquarantine_memory` ask; any other tool of the server is left to the permission mode. The claude.ai connector's tools (`mcp__claude_ai_memory__*` and `mcp__claude_ai_Memory__*`) are denied, since its calls would go outside these rules. Its tool names keep the connector's display name, case included, so name the account's connector `Memory` or `memory`: under any other name its tools aren't denied.

The store's host is deliberately not in the sandbox's allowed domains, by name or under a wildcard (`*.ts.net`, say): the MCP connection and the hook don't need it, and a session's own commands (`curl`, say) can't reach the REST API, so the ask rules are the only way to change or delete a memory. The shell checks these settings each time it is evaluated and fails if one is missing. It also fails when any allowed-domains entry, a project's own included, covers the store's host; the message names the entry and the host, and the fix is to narrow that entry or unset `COLDLOGIC_MEMORY_URL`. The gate builds the shell with the store and the switch both set, with neither, and with each alone. A store on this machine (`localhost`, `127.x.x.x`) is accepted with an evaluation warning (shown by `devenv --verbose`): the sandbox's `allowLocalBinding` is on, so a session's commands may reach it directly and bypass the ask rules.

`COLDLOGIC_DISABLE_AUTO_MEMORY=1` is independent of the URL. With the URL and not the switch, a session has both memories, and the hook's text says that built-in memory stays on this machine. With both, the store is the only memory. With the switch and no URL, a session has no memory at all.

The memory notes are scoped by tag: `scope:project:<owner>/<repo>` from the last two path segments of the checkout's `origin` remote (a URL with a host, or `host:owner/repo`; a local path gives no project scope), `scope:user:<login>` from `COLDLOGIC_MEMORY_USER`, and `scope:org` for every project. Scopes are labels, not permissions: anyone the tailnet lets reach the service can read, store and delete under any of them.

The hook verifies an `https://` store against `SSL_CERT_FILE` when that is set and not empty, and otherwise against the Nix CA bundle, as Claude Code may start it with no bundle in its environment.

The hook's requests share 3 seconds from its start, so a store that is down or slow costs a session about 3 seconds in all. After the first request that fails or runs out of time it asks nothing more. It prints the notes of the scopes it already has, if any, then a line naming the scopes it didn't recall, such as:

```
coldlogic: the memory store couldn't be reached, so these scopes weren't recalled: scope:user:alice, scope:org. The memory tools may be unavailable in this session.
```

To see what a session would be shown, run the hook by hand in a checkout:

```sh
coldlogic-memory-recall --url "$COLDLOGIC_MEMORY_URL" --user <login> --dir .
```

### Turning it on

In this order, so no memories go missing in between:

1. The host is up.
2. Set `COLDLOGIC_MEMORY_URL` and `COLDLOGIC_MEMORY_USER`, and refresh (enter `devenv shell` from a terminal, or start `claude` through the wrapper).
3. Import the existing auto memory files (below).
4. Set `COLDLOGIC_DISABLE_AUTO_MEMORY=1` and refresh again.

To roll back, unset the variables and refresh: the old memory files are untouched.

### Importing auto memory

`coldlogic-memory-migrate` copies Claude Code's auto memory files (`~/.claude/projects/<dir>/memory/*.md`, not `MEMORY.md`) into the store. Run it from a terminal: the sandbox keeps a session's commands away from the store. It never changes the files.

1. `coldlogic-memory-migrate --list` prints each directory that has memory files, with their count, and contacts nothing. A `.md` symlink in a memory directory is never followed or imported: `--list` adds a count of them (`2 symlinked, not imported`), and the other steps print each one as `skip (symlink, not imported)` and exit 1. Copy what it points to into a regular file, or store it by hand, before turning auto memory off.
2. Write a table, one `<key><TAB><scope>` row per directory, or per file to override its directory, with `#` comments allowed:

   ```
   # <dir>[/<file>.md]	<scope>
   -Users-example-Projects-widget	scope:project:example-org/widget
   -Users-example-Projects-widget/user_role.md	scope:user:example
   -Users-example-Projects-notes	scope:org
   -Users-example-scratch	skip
   ```

   The login, owner and repo in a scope are lower-cased (A to Z only) before they are checked and stored, as the recall hook lower-cases the ones it asks for, so `scope:project:Example-Org/Widget` is stored as `scope:project:example-org/widget`. One trailing `.git` is dropped from the repo, as the hook drops it from `origin`, so `example-org/widget.git` is stored as `example-org/widget`. A malformed row, an unknown scope, a scope with another non-ASCII letter where these go, or a key that names nothing stops it before the store is contacted. Any directory `--list` prints can have a row, one holding only symlinks included; a file row must name a regular file.
3. `coldlogic-memory-migrate --map <table>` is a dry run: it prints `store`, `skip (already imported)`, `conflict (same source_file, different content)`, `skip (table)`, `skip (unsupported frontmatter: ...)`, `skip (symlink, not imported)` or `unmapped` for every file, and stores nothing. It exits 1 if any file is `unmapped`, as `--apply` would refuse, or symlinked. A file is already imported only when the store holds a memory from the same file with the same content. A conflict means the store holds that file with other content (edited since, or another machine's file of that name): it is never stored, and the command exits 1 so you look at it. If it can't reach the store it prints `unknown (store not reached)` in place of the first three and exits 1. Read every line.
4. `coldlogic-memory-migrate --map <table> --apply` stores them. It refuses while any directory is unmapped, skips what is already imported, carries on past a failure, and prints the counts. Content the store already holds under another memory is reported as `skip (duplicate content in store)`, with its own count, when the store's refusal says duplicate (in its `message`, else its `detail`) with a status that isn't a 5xx; a server error is a failure. It exits 1 if anything failed, conflicted, had unsupported frontmatter or was a symlink, the symlinks counted apart; the other files are still stored.
5. Run the dry run again: every file the first run stored should now read `skip (already imported)`. A `store` line there means the store didn't keep the source file, so only its duplicate refusal stands between a rerun and a second copy.

It reads frontmatter values as Claude writes them: a leading byte order mark is dropped, CRLF and lone CR line ends are read (and stored) as LF, a `type` is lower-cased (A to Z only), `''` inside single quotes is one `'`, a ` # comment` after a closing quote or a bare `metadata:` is dropped, a plain value is kept whole (`on hold until #107 lands` keeps its `#107`, unlike YAML), and `~`, `null` or nothing is no value, so the description falls back to the name. A file whose frontmatter it can't read exactly (an opening `---` with no closing one, a `>` or `|` block, a value continued on the next line, an unclosed quote, other text after a closing quote, an escape JSON doesn't read) is never stored; fix the file, or store it by hand. A failed store prints the store's message, else its `detail`, else the HTTP status.

`--url` defaults to `$COLDLOGIC_MEMORY_URL` and `--projects` to `~/.claude/projects`; a URL with credentials, a query or a fragment stops it with exit 2 before anything is sent. Each memory is stored with its scope, `type:<type>` and `source:auto-memory` tags, so the whole import can be removed by that last tag.

### Cloud sessions

A cloud session clones the repository and gets none of this: `.claude/settings.json` and `.mcp.json` are links into a Nix store the cloud VM doesn't have, so it has no `memory` server, no recall hook, no rules and no `autoMemoryEnabled`. Only the claude.ai connector reaches the store there, under the connector's own settings. Auto memory in a cloud VM is lost with the VM, so leaving it on loses nothing.

## What's here

| Path | What it adds |
| --- | --- |
| `devenv.nix` | `ci`: `openspec`, which a project's gate runs there (a project with no language profile gets a `ci` profile holding it alone); `developer`: `git`, `openspec`, `gh-app`, `coldlogic-prune-worktrees`, `devenv` (the wrapper, `packages/devenv-wrapper.nix`); the nixfmt hook; `claude.code` permissions and deny rules; the guard hook; the marketplace, plugin and sandbox settings (what the shell may write and reach, the checkout's sibling `<checkout>.worktrees` directory included, and the `.env` files it may not read, in the checkout and its sibling worktrees); a session's `devenv` keeps its runtime dirs in `~/.cache/devenv/run`, through the `devenv` wrapper and a `SessionStart` hook that puts it on `PATH`, since the sandbox can write neither `/tmp` nor `/run/user/<uid>` and Claude Code drops `XDG_RUNTIME_DIR` from the settings' `env`; every shell puts the session's own value back for commands, and evaluation fails if the wrapper leaves the packages or the settings name the runtime dir; prek keeps its state in `~/.cache/prek` (`PREK_HOME`), one path from every checkout and worktree, rather than devenv's per-checkout `.devenv` state, which a session's sandbox can't write from another worktree, and evaluation fails if that is lost; the settings link points at `settings.json` in a store directory of its own (`modules/claude-settings-dir.nix`), not at a file directly in `/nix/store`, since Claude Code lists and watches the directory a linked settings file resolves into (#157), and evaluation fails if that is lost while `claude.code` is enabled; worktrees share the hooks git resolves, a session skips a hook install it can't write, and a missing hook is reported; the freshness warning; the `SessionStart` and `Stop` hooks and the terminal-shell task that start `coldlogic-prune-worktrees` in the background; the hooks that name the Rex tab and session (see "Rex names"), and evaluation fails if one of them is not in the background; OpenSpec's Claude Code skills, generated with the module's `openspec` at project scope (real directories in `.agents/skills`, linked from `.claude/skills`; nothing in the user's home) where the project ignores them and tracks none (the sandbox can't write `.claude/skills`, so tracked copies broke `git stash`, `rebase` and `switch`); with `COLDLOGIC_MEMORY_URL` set, the shared memory store's server, recall hook and permission rules, and with `COLDLOGIC_DISABLE_AUTO_MEMORY=1`, built-in auto memory off, both checked against the generated settings on every evaluation (see "Shared memory") |
| `packages/claude-guard.py` | The PreToolUse guard hook: denies force pushes, hard resets, deploys, a flake's dev shell, merges or approvals with the user's own `gh` credentials, `gh pr create` and `gh pr new` with them (a session opens PRs as the App, with `gh-app pr create`), and approvals by the App through `gh-app pr review --approve` and its merges and approvals through `gh-app api` (it merges through `gh-app pr merge`, turns on auto-merge through that or `gh-app pr create`, and approves through `gh-app pr approve`, which check the PR first), a Bash call that changes a project file in the common ways (`sed -i`, `perl -i`, `tee`, a `>` redirect, a script opening a file for writing; it points the session to the Edit and Write tools, which the project's rules allow without a prompt), and secrets files (`.env`, `.dev.vars` and their variants, not `.example`), however a command spells or wraps them. It allows a call only when every command of its sequences (`&&`, `||`, `;`, newlines) and pipelines, each optionally behind `devenv shell --`, is one an allow rule names or one that only reads (`grep`, `head`, `sort`, `jq` and the like); quoted heredoc bodies are data, and redirects to `/dev/null`, `/dev/stderr` or a scratch file under `$TMPDIR` keep a call allowed. Exactly `devenv --version`, `devenv -V`, `devenv version`, `devenv --help`, `devenv -h`, `devenv help`, and `devenv <subcommand> --help` or `-h` or `devenv help <subcommand>` count as commands that only read; any other `devenv` option the guard doesn't know asks. A `gh-app api` call that only reads needs no rule either: a REST call with no method or an explicit GET or HEAD (fields only with the method given), or `gh-app api graphql` with a `query` that holds no mutation, inline or as `-F query=@file` for a file in scratch or the project, which the guard reads; with `--hostname`, a full-URL endpoint, `--verbose`, a header other than `Accept` or `X-GitHub-Api-Version`, a `--jq` or `--template` filter that mentions `env`, or an option the guard doesn't know, it is left to Claude Code's rules, and `--input` or any other `@file` field asks. A `-F` field that names a secrets file is denied. A heredoc or here-string body that anything but a known data consumer reads (a read-only filter, `git commit -F -` or `-F-`, `gh-app ... --body-file -` or `--body-file=-`, a `tee` to scratch files only) is checked for denies as a script. Every rule is matched against each command of a call both as written, wrapper included, and unwrapped. Loops, subshells, substitutions and other constructs it doesn't follow get no allow, a call that defines a shell function asks, piping `scripts/check.sh` into another command (directly, through a shell, or in a group or subshell that is piped) is denied, in any call it can read, unless a plain top-level `set -o pipefail` comes first, and so is following it with anything but `&& ...` at its own level (the operator after its subshell's `)` or group's `}` counts; what a `&&` leads to may hold any), backgrounding it with `&`, or running it inside `$( )`, backticks, `<( )` or `>( )`. Options that run a program, wait for an editor or drop refs (`git fetch --upload-pack`, `git commit -e`, `git tag -e`, a `git commit` or annotated or signed `git tag` without a message, `git fetch --prune` or a `+`/`:` refspec, any prefix git accepts of those long options, `tail -f`) get no allow, nor a word starting `-o` outside `grep`, `egrep`, `fgrep`, `rg` and `set`, nor a cluster holding `o` (`-qo`) for `unzip`, `7z`, `ssh`, `scp`, `sftp`, `curl`, `wget`, `cc`, `gcc`, `clang`, `sort` and `mount`. A `~` is plain only in a git revision (`HEAD~1`). Everything else goes to Claude Code's own rules. A linked worktree of the project's own repository, under `.claude/worktrees` or beside the checkout in `<checkout>.worktrees` (and nowhere else), is judged like the root, and so is a single `git -C` naming the checkout the command already runs in. The main checkout stays on its default branch (`origin/HEAD`, else an existing `main` or `master`, else `main`): where a command runs there, after any `git -C` and a literal `cd` or `pushd`, a `git switch` or `git checkout` that creates a branch, detaches HEAD or checks out anything else is denied, in any part of a call and any option prefix or cluster, with a pointer to `EnterWorktree` or `isolation: "worktree"`. `git switch main`, `git checkout HEAD` or `@`, file restores (`git checkout -- <paths>`, `<rev> -- <paths>`, `-p`, an existing path that names no branch, tag or remote branch, since git prefers the ref) and everything else are left alone, and so are linked worktrees anywhere and nested repositories: there `git switch --no-track -c <type>/<name> origin/main` and the other unforced switches run with no prompt under the `git switch *` rule, and the forced forms ask. In the project's repository, a `git switch` or `git checkout` that would set up tracking (`--track` or `-t`, or a new branch from a remote-tracking start point without `--no-track`) is denied with a pointer to `--no-track`, since the sandbox protects `.git/config`. The main checkout is found from the project root, through a linked worktree's `.git` file when the session starts in one. The project's own worktrees are found from it the same way, so a session that starts in one treats the others, and those under its own `.claude/worktrees`, as a session in the main checkout does, their `.claude` directories and shell edits included; the main checkout itself stays outside that session's project. A cd in a subshell, pipeline stage or background doesn't carry past it. Where it can't tell (a cd it can't read, `cd -`, `popd`, or `env -C` or `sudo -D`, also through the shell, `env -S`, `find -exec` or runner they start), such a switch asks, unless a deny elsewhere in the call wins. `git worktree add -B` and a forced `git worktree remove`, in any prefix git accepts, ask. A backstop, not a boundary. Its cases in `claude-guard-test.py` run when it builds. |
| `packages/prune-worktrees.nix` | `coldlogic-prune-worktrees`: removes the project's merged worktrees under `<checkout>.worktrees/` and `.claude/worktrees/`, their local branches and `branch.<name>` config when a merged PR covers the branch (a worktree on `main` or a lagging `staging` goes, the branch stays), and local branches no worktree has that are exactly the head of a PR merged into the default branch, then runs `git worktree prune` when every missing worktree is in those two places and their directories' parents exist on the checkout's device (an unmounted volume isn't pruned), and none was moved by hand with staged changes or abandoned commits. It never deletes a long-lived branch: the default branch, or one named, in any case, `main`, `master`, `develop`, `dev`, `staging`, `production`, `prod`, `release/*` or `hotfix/*`. A worktree counts as merged when it's in the local `origin/main` (it never fetches) or in the head commit of a PR from its branch merged into the default branch, from one `gh-app` call per run, which covers squash merges. It never removes the main checkout, a locked or dirty worktree (untracked files, skip-worktree or assume-unchanged entries, or a rebase in progress included, and ignored files other than regenerable or generated ones such as a top-level `node_modules`, `.claude/settings.json` or `.devenv` caches, so `.env`, or a devenv service's data under `.devenv/state`, keeps it), a branch only because it is an ancestor of main, unmerged commits (abandoned ones in a worktree's HEAD reflog included, unless a merged PR's head holds them), the session's own worktree, one a process works in or whose HEAD moved or that got dirty during the run, or anything with git or devenv activity in the last 6 hours, and it never forces a removal or touches a remote branch. The session hooks and the terminal shell run it detached (a session's own Bash can't, as the sandbox protects other worktrees' `.git`), at most once every 10 minutes; it prints nothing and logs to `.git/coldlogic-prune.log` each removal, before making it, with its commit and the command that restores it (shell-quoted, safe to paste), and each reason for keeping something when it changes. When that log can't be used (a link, a hard link, another user's file), it prints one line on stderr naming it and removes nothing. `coldlogic-prune-worktrees --dry-run` lists what it would remove, each worktree's branch included. Its cases in `prune-worktrees-test.sh` run when it builds |
| `packages/session-shell.nix` | `coldlogic-session-shell`: what a shell does differently inside a Claude Code session: whether the hook install is skipped, the missing-hook notice, whether this checkout is the one the session reads its Claude Code files from, and each notice once per session. The `devenv` wrapper asks it whether a session is running (`coldlogic-session-shell in-session`). Its cases in `session-shell-test.sh` run when it builds |
| `packages/openspec-files.nix` | `coldlogic-openspec-files`: the `coldlogic:openspec-files` task's logic: the opt-in check, the stamp, `openspec init --tools claude --scope project` with OpenSpec's per-user directories redirected and the module's own list of workflows in place of the user's, and the notices. It leaves OpenSpec's `.gitkeep` in an empty or missing `openspec/specs` and `openspec/changes/archive`, worth committing. Its cases in `openspec-files-test.sh` (a stub `openspec`) run when it builds |
| `packages/memory-recall.nix` | `coldlogic-memory-recall`: the shared memory store's `SessionStart` hook. It prints the text on saving and updating and the first line of each memory under the session's project, user and organisation scopes, within 9,000 characters, each note as its first line with text, or `(empty)`, sanitised onto one line (tabs and other whitespace as one space, control and invisible characters removed, the ends trimmed) inside `<coldlogic-memory-notes>` markers; it gives a store that is down or slow about 3 seconds in all, sends nothing but its three queries (no proxy, no redirects), and always exits 0 with nothing on stderr. In the developer shell whether or not a store is configured. Its cases in `memory-recall-test.sh` run when it builds, against a stub for `curl` |
| `packages/memory-migrate.nix` | `coldlogic-memory-migrate`: the one-off import of auto memory files into the store, from a terminal, with a dry run by default and a table mapping each project directory to a scope (see "Importing auto memory"). It never changes the files. Its cases in `memory-migrate-test.py` run when it builds, with fakes for HTTP |
| `packages/claude-wrapper.nix` | `claude`, ahead of the real Claude Code on the developer shell's `PATH`. Outside a session it first refreshes the checkout's generated files (`devenv --quiet tasks run devenv:files`, at the top of the checkout the current directory is in), so every session it starts has current settings; then it starts the real `claude` with the same arguments, directory and streams, and with `COLDLOGIC_DEVENV_SESSION=1`, which marks everything that session runs. The shell counts as inside a session when that marker is set, or Claude Code's `CLAUDECODE` is, for sessions started another way. Inside a session the wrapper only starts `claude`. If the refresh fails it says so, and starts `claude` only when the settings file (`claude.code.settingsPath`) is there, unless `COLDLOGIC_START_WITHOUT_SETTINGS=1` is set. Its cases in `claude-wrapper-test.sh` run when it builds |
| `packages/devenv-wrapper.nix` | `devenv`, ahead of the developer's own on the developer shell's `PATH`. In a session (the test `coldlogic-session-shell in-session` answers) it starts the real `devenv` with `XDG_RUNTIME_DIR=~/.cache/devenv/run`, made or set to mode 0700, since the sandbox can write neither `/run/user/<uid>` nor `/tmp` (#163), and every shell then puts the session's own value back (`packages/runtime-dir-restore.sh`), so commands still find the user bus and Rex's socket. So does a project's `enterShell`, unless it is ordered `mkBefore`, which runs first. A base that is a link, not a directory or another user's isn't used: it says so on stderr. Outside a session it changes nothing. `DEVENV_RUNTIME` names the dir a shell uses (`.devenv/run` points at whichever shell entered last). A session's and a terminal's differ on Linux, so `devenv up` processes started in one aren't seen from the other. An IDE extension's terminal, which has `CLAUDECODE` set, counts as a session. The dir takes `len($HOME) + 34` bytes of a socket's path, whose limit is 104 bytes on macOS and 108 on Linux, so a long home or a deeply nested socket can run out. Its cases in `devenv-wrapper-test.sh` run when it builds |
| `packages/session-env.nix` | `coldlogic-session-env`: the `SessionStart` hook, on every source, that appends one line to `CLAUDE_ENV_FILE` putting the `devenv` wrapper's directory first on `PATH` unless it is already listed, for sessions not launched from the devenv shell. It also makes `~/.cache/devenv/run` (0700), as the `claude` wrapper does before its refresh, because on Linux the sandbox can't open a path that doesn't exist yet. A session reads its hooks when it starts, so a running one needs a restart to get it. It keeps what other hooks wrote, prints nothing and always exits 0. Its cases in `session-env-test.sh` run when it builds |
| `packages/rex-names.nix` | `coldlogic-rex-names`: the hooks that name the Rex session after the project and the Rex tab after the stage of the work (see "Rex names"), from session start and end, agents and code reviews starting, Bash calls that created a branch or opened or viewed a PR, and the end of a turn. It runs only `rex whoami`, `session inspect`, `session rename` and `window rename`, on the tab that holds its own pane, replaces only Rex's default names and its own, prints nothing and always exits 0. Where `REX_BLOCK` or `rex` is absent it does nothing. `rex` is the user's own. Its cases in `rex-names-test.sh` (a stand-in for `rex`) run when it builds |
| `profiles/rust-lib` | Rust with wasm32 in `build`, at the version the module supports (`languages.rust.version`, 1.99.1; a project can set its own); the slimmed `ci` toolchain; rust-analyzer, docs and the check-only `rustfmt` and `clippy` hooks in `developer`, and the sandbox allowances for cargo's caches, crates.io and the Rust docs |
| `profiles/rust-worker` | `rust-lib` plus `worker-build` (pinned by the module at the line `coldlogic.workerBuild.line` selects: the newest it carries by default, 0.9; it must match the project's `worker` crate's minor version), `wasm-pack`, `topcoat` (for `topcoat fmt`, built with the profile's Rust), the `cloudflare` plugin, and the sandbox allowances for wrangler's and the Worker build tools' state and the Cloudflare hosts |
| `packages/topcoat-cli.nix` | The Topcoat CLI at the Topcoat version the projects pin, which `topcoat fmt` needs to read their macros. Bump it with that pin |
| `packages/worker-build.nix` | worker-build, one pinned patch per minor line the module carries (0.9.0 for 0.9), built with nixpkgs' Rust. Bump a line or add one there |
| `packages/gh-app.nix` | `gh-app <gh args>`: one `gh` call as `coldlogic-ai[bot]`. `gh-app pr merge` merges only the App's own PRs, approved at their head commit, and refuses `--admin`; with `--auto` it checks instead that the base branch's rules require an approval and dismiss it on push, since GitHub then holds the merge until that approval is in. `gh-app pr create` (and its alias `pr new`) opens a session's PR as it must be: it adds `--reviewer` with the approver (`GH_APP_APPROVER`, default `derekjw`) unless a reviewer is given, refuses a draft and `--web` before the key is read, and then turns on squash auto-merge for the new PR through the same checks as `pr merge --auto`. It captures gh's stdout to read the PR's URL, so gh never prompts: give `--title` and a body, or `--fill`. The URL is all it prints on stdout; when the PR is open and auto-merge couldn't be turned on, it exits non-zero and says why on stderr, with the command to run (`gh-app pr merge <n> -R <owner/repo> --auto --squash`) when a read or the merge call failed rather than a check refusing, and the PR must not be created again. `gh-app pr merge <n> --disable-auto` turns auto-merge off for a PR that must not merge on approval. `gh-app pr approve <number> [-R owner/repo]` is the only way the App approves: it refuses unless the PR is in a `coldlogicsolutions` repository, open and not a draft, its author is a person who is an active member of the `coldlogicsolutions` `developer` team (read each time, which needs the App's organization permission Members: read), and the App has its own submitted review on the head commit, dismissed ones aside, with no change request of its own standing there; it pins the approval to that commit and withdraws it if meanwhile the head moved or the PR was closed or made a draft. `gh-app pr review --approve` is refused, and so is a `pr review` that names neither `--comment` nor `--request-changes` (gh would ask, offering to approve), as is an option before the subcommand (`gh-app pr -R o/r review`), an empty word there, or any word after a help or version option there (`gh-app pr --help merge`), all before the key is read. When gh's cache directory (`$XDG_CACHE_HOME/gh`, or `~/.cache/gh`) can't be written, as in a sandboxed session, gh runs with `XDG_CACHE_HOME` set to `${TMPDIR:-/tmp}/gh-app-cache-<uid>`, so `gh-app run view <id> --log` works there without widening the sandbox; that directory is used only when it is a real directory of the user's with mode 0700, and otherwise `gh-app` warns on stderr and runs gh as it is. Elsewhere gh keeps its own cache. Its cases in `gh-app-test.sh` run when it builds. The key path comes from `GH_APP_KEY` (default `~/.config/github/coldlogic-ai.pem`) |
| `scripts/adopt.sh` | Moves a project onto this module, or sets up a new one with it (see "Adopting it") |
| `scripts/adopt-test.nix` | Runs `scripts/adopt.sh --no-update` in a fresh git repository and fails if any `.nix` file it creates isn't `nixfmt --check` clean, since the module's git hook would reject it at the project's first commit. Built by `scripts/check.sh` (`adopt: nixfmt`) |
| `scripts/openspec-layout-test.nix` | Runs `packages/openspec-files-layout-test.sh`: the pinned `openspec`'s real `openspec init` in the build sandbox, pinning the layout it writes and that the prune recognises it. Built by `scripts/check.sh` (`openspec layout`) and by nothing else, so a project whose nixpkgs has another `openspec` still builds its shell |
| `templates/` | The workflow that proposes `devenv update coldlogic-devenv` as a PR, weekly and whenever main moves |
| `.github/workflows/dispatch-updates.yaml` | On every push to main, builds the `ci` and `developer` shells of each fixture in `tests/fixtures` on x86_64 Linux, aarch64 Linux (a GitHub-hosted arm64 runner, for the organization's self-hosted one) and macOS and pushes them to the `coldlogic` cachix cache, then sends each repository with the update workflow the `coldlogic-devenv-updated` event, so it updates now. The update workflow aligns the project's `nixpkgs`, `rust-overlay` and `git-hooks` with the module's lock, so those cached shells are the project's, and turns on auto-merge for the PR |
| `scripts/check.sh` | The gate every change to this repository passes before a commit: the guard's test cases, `nixfmt --check`, `shellcheck`, `openspec validate --all --strict`, an adoption check (it runs `scripts/adopt.sh` in a fresh repository and checks the `.nix` files it creates with `nixfmt --check`, that git then ignores OpenSpec's generated layout and nothing else under `.agents/`, and that a project adopted earlier gets the new lines: `scripts/adopt-test.nix`), the layout the pinned `openspec` writes (`openspec layout`: `scripts/openspec-layout-test.nix`), and four builds of this repository's shell (`build: shell` with neither the memory store nor the auto memory switch, `(memory store)` with both, `(memory store, auto memory on)` with the store alone and `(auto memory off)` with the switch alone; the store's host never resolves) and of each fixture's `ci` and `developer` shells, then checks that each fixture's `ci` shell has `openspec` (`ci openspec: <fixture>`), running it from the shell's own packages because the gate's `PATH` already has one, and enters that shell through the `devenv` wrapper as a session with an `XDG_RUNTIME_DIR` of mode 0555 (`runtime dir: <fixture>`), checking that devenv's runtime dir is under `~/.cache/devenv/run` (of a scratch home) and that the command and a plain `enterShell` fragment see the caller's value. It runs every check, prints a summary and exits non-zero if any failed. Its tools come from the nixpkgs revision `devenv.lock` pins (`scripts/check-tools.nix`), so a session, a terminal and CI agree |
| `.github/workflows/check.yaml` | Runs `scripts/check.sh` as the `check` job, on Linux, for every pull request and every push to main. It only reads the `coldlogic` cache and has no secrets |
| `tests/fixtures/` | A stand-in project per profile, built by the cache job with this repository's `devenv.lock` |

`rust-gui` (proxcarta) and `node-web` (paintinator, voxcarta) are added when those projects move to devenv.

## Working on the module

This repository's own `devenv.yaml` makes `devenv.nix` here its shell too, so sessions working on the module run under the settings, guard hook and plugin it gives every project.

Run the gate before each commit:

```
devenv shell --quiet -- scripts/check.sh
```

It exits non-zero if any check failed, and the pull request runs it again as the `check` job.

### Testing the guard

To find out what the guard decides for a command, don't run the command. The guard judges a call; it doesn't contain it. Whatever it lets through runs for real, and so does anything a probe script leaves behind when a heredoc ends early (#79: a reviewer's probe posted PR comments and made a commit).

Use one of these instead:

- Add a case to `packages/claude-guard-test.py` and run the cases:

  ```
  devenv shell --quiet -- python3 -I packages/claude-guard-test.py
  ```

- Load `packages/claude-guard.py` in Python and copy `POLICY` from that test file, as its first lines do. Set where the call runs with `guard.WORKING.update(cwd=<dir>, root=<project root>)`: without a cwd, path checks are skipped and the probe says `None` where the real guard would ask or deny. Then call `guard.decide("Bash", {"command": "<the command>"}, POLICY)` on the command as a string. It returns the decision and its reason, or `None` when the call is left to Claude Code's rules.

This holds for reviewers and subagents too: the command under test stays a string.

## Staying current

Each project pins the module in `devenv.lock`, so CI images keyed on that file stay stable. The update workflow proposes the update as a PR, weekly and whenever the module's main moves, and the shell warns when the pin is behind:

```
coldlogic-devenv is behind (locked 1a2b3c4, latest 5d6e7f8); run: devenv update coldlogic-devenv
```

The plugin's SessionStart hook runs the same comparison, so Claude mentions it too.

## Local development

Point one project at a checkout while you work on the module. devenv 2.2 and later picks up changes to a local `path:` input automatically. Never commit this change:

```yaml
  coldlogic-devenv:
    url: path:../coldlogic-devenv/
    flake: false
```

For the plugin, run Claude Code with `claude --plugin-dir ../claude-plugins-coldlogic/plugins/coldlogic`.
