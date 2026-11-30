#!/usr/bin/env bash
# Runs the real `openspec init`, through openspec-files.sh. Never run it
# outside a Nix build: if openspec-files.sh ever stops redirecting it, it
# would write to whatever HOME it has. scripts/openspec-layout-test.nix, a
# step of the gate, runs it:
#
#   bash openspec-files-layout-test.sh <openspec-files.sh> <session-shell.sh> <openspec store path> <prune-worktrees.sh>
#
# Pins the layout `openspec init` writes, so that an openspec upgrade that
# changes it fails the gate (#144), and that the prune recognises it.
set -euo pipefail

script="${1:?usage: openspec-files-layout-test.sh <openspec-files.sh> <session-shell.sh> <openspec store path> <prune-worktrees.sh>}"
session_shell="${2:?missing session-shell.sh}"
want="${3:?missing the openspec store path}"
prune="${4:?missing prune-worktrees.sh}"
root="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$root"' EXIT

# HOME starts empty and the XDG directories are unset, so anything the script
# doesn't redirect lands in HOME and is seen.
export HOME="$root/home"
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CEILING_DIRECTORIES="$root"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
mkdir -p "$HOME" "$root/bin"
cat >"$root/bin/coldlogic-session-shell" <<EOF
#!$BASH
exec "$BASH" "$session_shell" "\$@"
EOF
chmod +x "$root/bin/coldlogic-session-shell"
export PATH="$root/bin:$PATH"

# The message comes last: nix shows the end of a failed build's log.
fail() {
  find "$HOME" .agents .claude -mindepth 1 -printf '%y %p %l\n' >&2 || true
  echo "FAIL: $1" >&2
  exit 1
}

# Every skill the configuration in openspec-files.sh asks for, and the router
# skill, `openspec`: an upgrade that drops or renames one fails here.
skills="openspec
openspec-apply-change
openspec-archive-change
openspec-bulk-archive-change
openspec-continue-change
openspec-explore
openspec-ff-change
openspec-new-change
openspec-onboard
openspec-propose
openspec-sync-specs
openspec-update-change
openspec-verify-change"
skill_dirs() { find .agents/skills -mindepth 1 -maxdepth 1 -type d -printf '%f\n' | LC_ALL=C sort; }

# shows <lines>: git status shows exactly these lines, in this order.
shows() { [ "$(git status --porcelain --untracked-files=all)" = "$1" ]; }
ARCHIVE_ANCHOR="?? openspec/changes/archive/.gitkeep"
SPECS_ANCHOR="?? openspec/specs/.gitkeep"

# project <name> [<file>...]: a committed repository with the lines adopt.sh
# adds, and those files.
project() {
  p="$root/$1"
  state="$root/state-$1"
  shift
  mkdir -p "$p/openspec"
  cd "$p"
  git -c init.defaultBranch=main init -q
  echo "schema: spec-driven" >openspec/config.yaml
  local f
  for f in "$@"; do
    mkdir -p "$(dirname -- "$f")"
    echo "the project's own" >"$f"
  done
  printf '%s\n' '/.claude/skills/openspec*' /.claude/commands/opsx/ \
    '/.agents/skills/openspec*' /.agents/skills/.openspec-target >.gitignore
  git add -A
  git commit -qm base
  cp openspec/config.yaml "$root/config.yaml"
}

# generate: runs the script once; its stderr is in $root/err.
generate() {
  code=0
  DEVENV_ROOT="$p" DEVENV_STATE="$state" "$BASH" "$script" "$want" 2>"$root/err" || code=$?
}

# clean_run <what>: the last generate succeeded, and said nothing.
clean_run() {
  if [ "$code" != 0 ] || [ -s "$root/err" ]; then
    fail "$1: exit $code; stderr: $(cat "$root/err")"
  fi
}

# The prune's own clean check, taken out of its script function by function:
# is_clean and what it calls. A function this doesn't name makes the prune's
# code fail here, not pass.
functions="$(sed -n '/^q() {.*}$/p' "$prune")"
for f in only_files devenv_disposable readable_dir openspec_skill_dir openspec_shared_skills \
  openspec_agents_dir regenerable is_clean; do
  body="$(sed -n "/^$f() {/,/^}/p" "$prune")"
  [ -n "$body" ] || fail "prune-worktrees.sh has no $f"
  functions+=$'\n'$body
done
eval "$functions"
why=""
# prunable <what>: the prune would lose nothing with this checkout.
prunable() { is_clean "$p" || fail "the prune keeps it, with $1: $why"; }

project p
generate

# 1. It succeeded, and said nothing.
clean_run "a fresh project"

# 2. The run counted.
[ "$(head -n 1 "$state/coldlogic-openspec")" = "$want" ] || fail "the stamp isn't the store path"

# 3. Nothing in the user's home.
[ -z "$(find "$HOME" -mindepth 1)" ] || fail "something was written to HOME"

# 4. No tracked file changed, and nothing new that git shows but a .gitkeep,
# empty and a regular file, in each of the two directories that were missing.
cmp openspec/config.yaml "$root/config.yaml" || fail "openspec/config.yaml changed"
shows "$ARCHIVE_ANCHOR"$'\n'"$SPECS_ANCHOR" || fail "git status: $(git status --porcelain --untracked-files=all)"
for a in openspec/changes/archive/.gitkeep openspec/specs/.gitkeep; do
  if [ -L "$a" ] || [ ! -f "$a" ] || [ -s "$a" ]; then fail "$a isn't an empty regular file"; fi
done

# 5. The list of tools is a regular file.
if [ -L .agents/skills/.openspec-target ] || [ ! -f .agents/skills/.openspec-target ]; then
  fail ".agents/skills/.openspec-target isn't a regular file"
fi

# 6. The two names the script's probes and adopt.sh's lines are built on.
for s in openspec openspec-explore; do
  if [ -L ".agents/skills/$s/SKILL.md" ] || [ ! -f ".agents/skills/$s/SKILL.md" ]; then
    fail ".agents/skills/$s/SKILL.md isn't a regular file"
  fi
done

[ "$(skill_dirs)" = "$skills" ] || fail "the skills are: $(skill_dirs | tr '\n' ' ')"

# 7. No link in .agents.
[ -z "$(find .agents -type l)" ] || fail "a link in .agents"

# 8. The prune takes all of it for openspec's, once the two .gitkeep are
# committed: with adopt.sh's lines, which list each entry, and with .agents
# ignored whole. And not when something else is in it, so the check has teeth.
git add openspec
git commit -qm anchors
git status --porcelain --ignored=matching | grep -q '^!! \.agents/skills/openspec' ||
  fail "git status lists no ignored skill"
prunable "adopt.sh's lines"
echo x >.agents/skills/openspec-explore/stray.txt
if is_clean "$p"; then fail "the prune takes a stray file in a skill for openspec's"; fi
rm .agents/skills/openspec-explore/stray.txt
echo /.agents/ >>.git/info/exclude
prunable "all of .agents ignored"
: >.git/info/exclude

# 9. Nothing in .claude but a link to each skill. So no .claude/commands.
other="$(find .claude -mindepth 1 -printf '%y %p\n' | grep -vxE \
  -e 'd \.claude/skills' -e 'l \.claude/skills/openspec[^/]*' || true)"
[ -z "$other" ] || fail "unknown in .claude: $other"
links=0
for l in .claude/skills/openspec*; do
  [ "$(readlink -- "$l")" = "../../.agents/skills/${l##*/}" ] || fail "$l links to $(readlink -- "$l")"
  links=$((links + 1))
done
dirs="$(find .agents/skills -mindepth 1 -maxdepth 1 -type d -name 'openspec*' | wc -l)"
[ "$links" -eq "$dirs" ] || fail "$links links for $dirs skills"

# 10. The whole layout is ignored.
for i in .claude/skills/openspec .claude/skills/openspec-explore \
  .agents/skills/openspec .agents/skills/openspec-explore .agents/skills/.openspec-target; do
  git check-ignore -q "$i" || fail "$i isn't ignored"
done

# 11. A configuration naming fewer workflows, in a checkout holding all the
# skills.
mkdir -p "$root/few/openspec"
echo '{"profile":"custom","delivery":"skills","workflows":["propose"]}' >"$root/few/openspec/config.json"
XDG_CONFIG_HOME="$root/few" XDG_DATA_HOME="$root/few-data" XDG_STATE_HOME="$root/few-state" \
  DO_NOT_TRACK=1 OPENSPEC_TELEMETRY=0 OPENSPEC_NO_UPDATE_CHECK=1 \
  openspec init --tools claude --scope project --no-animation </dev/null >"$root/few.out" 2>&1 ||
  fail "init with fewer workflows: $(cat "$root/few.out")"
[ "$(skill_dirs)" = "openspec"$'\n'"openspec-propose" ] ||
  fail "with fewer workflows, the skills are: $(skill_dirs | tr '\n' ' ')"
left="$(find .claude/skills -mindepth 1 -printf '%y %f\n' | LC_ALL=C sort)"
[ "$left" = "l openspec"$'\n'"l openspec-propose" ] || fail "with fewer workflows, .claude/skills holds: $left"
[ -z "$(find "$HOME" -mindepth 1)" ] || fail "init with fewer workflows wrote to HOME"

# 12. A project with content in both directories gets no .gitkeep, and one
# with content in only one gets the other's. An empty directory, which git
# doesn't track, counts as a missing one does.
project full openspec/specs/a/spec.md openspec/changes/archive/b/proposal.md
generate
clean_run "a project with content"
shows "" || fail "a project with content: git status: $(git status --porcelain --untracked-files=all)"
project empty
generate
clean_run "a second fresh project"
project half openspec/specs/a/spec.md
mkdir -p openspec/changes/archive
generate
clean_run "a project with an empty archive"
shows "$ARCHIVE_ANCHOR" || fail "a project with an empty archive: git status: $(git status --porcelain --untracked-files=all)"

# 13. shows rejects anything else: an untracked file, beside either answer it
# accepts, and a changed tracked one.
for s in openspec/stray openspec/specs/stray .agents/stray .claude/stray; do
  cd "$root/empty"
  echo x >"$s"
  if shows "$ARCHIVE_ANCHOR"$'\n'"$SPECS_ANCHOR"; then fail "$s isn't noticed beside the two .gitkeep"; fi
  rm "$s"
  shows "$ARCHIVE_ANCHOR"$'\n'"$SPECS_ANCHOR" || fail "the two .gitkeep alone aren't accepted"
  cd "$root/full"
  echo x >"$s"
  if shows ""; then fail "$s isn't noticed"; fi
  rm "$s"
done
echo x >>openspec/config.yaml
if shows ""; then fail "a changed openspec/config.yaml isn't noticed"; fi

# 14. What a pre-2.0 openspec left: real directories in .claude/skills, and
# commands. These are fabricated. OpenSpec knows an old file of its own by a
# hash of its contents, so to it these are old files somebody edited: this
# pins what becomes of those, and says nothing about unedited ones.
project old .claude/skills/mine/SKILL.md
for s in openspec-explore openspec-propose; do
  mkdir -p ".claude/skills/$s"
  printf -- '---\nname: %s\nmetadata:\n  author: openspec\n  generatedBy: "1.2.0"\n---\nedited\n' "$s" >".claude/skills/$s/SKILL.md"
done
mkdir -p .claude/commands/opsx
printf -- '---\nname: "OPSX: Explore"\n---\nedited\n' >.claude/commands/opsx/explore.md
generate
clean_run "pre-2.0 files"
[ "$(head -n 1 "$state/coldlogic-openspec")" = "$want" ] || fail "pre-2.0 files: the stamp isn't the store path"
# The skills become links, edited or not, and the command stays.
for s in openspec-explore openspec-propose; do
  [ "$(readlink -- ".claude/skills/$s")" = "../../.agents/skills/$s" ] || fail "pre-2.0 files: .claude/skills/$s isn't the link"
done
[ "$(skill_dirs)" = "$skills" ] || fail "pre-2.0 files: the skills are: $(skill_dirs | tr '\n' ' ')"
found="$(find .claude -mindepth 1 ! -path '.claude/skills/mine*' ! -type l -printf '%y %p\n' | LC_ALL=C sort)"
[ "$found" = "d .claude/commands
d .claude/commands/opsx
d .claude/skills
f .claude/commands/opsx/explore.md" ] || fail "pre-2.0 files: not links: $found"
[ "$(tail -n 1 .claude/commands/opsx/explore.md)" = edited ] || fail "pre-2.0 files: the command changed"
# The project's own skill is tracked, so a change to it would show here.
shows "$ARCHIVE_ANCHOR"$'\n'"$SPECS_ANCHOR" || fail "pre-2.0 files: git status: $(git status --porcelain --untracked-files=all)"
cmp openspec/config.yaml "$root/config.yaml" || fail "pre-2.0 files: openspec/config.yaml changed"
[ -z "$(find "$HOME" -mindepth 1)" ] || fail "pre-2.0 files: something was written to HOME"

echo "layout: $links skills, $links links"
