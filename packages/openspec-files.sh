#!/usr/bin/env bash
# Generates OpenSpec's Claude Code skills for the checkout at $DEVENV_ROOT,
# from the module's openspec, where the project opted in by ignoring them.
# Built as `coldlogic-openspec-files` (openspec-files.nix), whose build runs
# the cases in openspec-files-test.sh (a stub openspec). The gate runs
# openspec-files-layout-test.sh (the real one). devenv.nix runs it as the
# coldlogic:openspec-files task.
#
#   coldlogic-openspec-files <openspec store path>
#
# The stamp holds the store path and $config below: generation runs again
# when either changes or the skills are gone. Exits 0 whatever happens (2 on
# bad usage): it never fails the shell.
#
# OpenSpec 2 writes the skills as real directories in .agents/skills, with a
# relative link to each from .claude/skills, and writes no opsx commands.
# Unless told otherwise it installs them in the user's home, and at any scope
# it records the project in its per-user data directory: so always
# `--scope project`, and its per-user directories point at a directory that
# is removed afterwards. Nothing here writes outside the project, the devenv
# state directory and that directory, and nothing edits .gitignore. In the
# project, git shows nothing new but a .gitkeep in openspec/specs and in
# openspec/changes/archive, where that directory was empty or missing.
set -euo pipefail

# The OpenSpec configuration init runs with, in place of the user's: the
# workflows every checkout gets a skill for, beside the router skill, which
# openspec adds. The only copy of the list.
config='{"profile":"custom","delivery":"skills","workflows":["propose","explore","new","continue","apply","update","ff","sync","archive","bulk-archive","verify","onboard"]}'

if [ "$#" != 1 ] || [ -z "$1" ]; then
  echo "usage: coldlogic-openspec-files <openspec store path>" >&2
  exit 2
fi
want=$1$'\n'$config
[ -n "${DEVENV_ROOT:-}" ] || exit 0
cd -- "$DEVENV_ROOT" || exit 0

# notice <key> <text>: once per session (packages/session-shell.sh), and
# printed plainly if the helper can't run. forget <key>: the condition is
# gone.
notice() { coldlogic-session-shell notice "$1" "$2" || echo "$2" >&2; }
forget() { coldlogic-session-shell clear "$1" || true; }

# Only 10, which only a session gets, skips: a terminal shell, the session's
# own checkout and a helper that fails any other way run as before.
own=0
coldlogic-session-shell own-checkout || own=$?
[ "$own" != 10 ] || exit 0
[ -f openspec/config.yaml ] || exit 0

# Whether git ignores path $1. Any other answer, an error included, is "no".
# Each path asked about is one git can test with the links in place: a path
# below a link (.claude/skills/openspec-explore/SKILL.md) makes git exit 128,
# "beyond a symbolic link" (#144).
ignored() { git check-ignore -q -- "$1" 2>/dev/null; }

# Opted in: git ignores the whole layout and tracks none of it. Two names in
# each directory, since a pattern for `openspec-*` misses the skill named
# `openspec`. Keep these in step with the lines scripts/adopt.sh adds.
opted_in=1
for p in .claude/skills/openspec .claude/skills/openspec-explore \
  .agents/skills/openspec .agents/skills/openspec-explore .agents/skills/.openspec-target; do
  ignored "$p" || opted_in=""
done
# When git can't say what it tracks, nothing is known to tell anyone.
tracked=$(git ls-files -- '.claude/skills/openspec*' '.agents/skills/openspec*' .agents/skills/.openspec-target 2>/dev/null) || exit 0
[ -z "$tracked" ] || opted_in=""

if [ -z "$opted_in" ]; then
  # Say so only where the project shows it meant to opt in: it ignores the
  # .claude side, or the commands a pre-2.0 openspec wrote, which is what
  # adopt.sh added before OpenSpec 2. A project that ignores none of these
  # tracks its skills on purpose, or has none. Tracked files are named first:
  # adopt.sh untracks them, a skill of the project's own included. One line:
  # git quotes a newline in a path.
  if ! ignored .claude/skills/openspec && ! ignored .claude/skills/openspec-explore &&
    ! ignored .claude/commands/opsx/explore.md; then
    forget openspec-ignore
  elif [ -n "$tracked" ]; then
    notice openspec-ignore "coldlogic: OpenSpec's Claude Code skills aren't generated here: git tracks files at the paths they go to, such as ${tracked%%$'\n'*}; coldlogic-devenv's scripts/adopt.sh untracks them (they stay on disk) and adds the ignore lines: rename a skill of your own first, as names starting with openspec are OpenSpec's"
  else
    notice openspec-ignore "coldlogic: OpenSpec's Claude Code skills aren't generated here: git must ignore /.claude/skills/openspec*, /.agents/skills/openspec* and /.agents/skills/.openspec-target, and track none of them; run coldlogic-devenv's scripts/adopt.sh to fix that"
  fi
  exit 0
fi
forget openspec-ignore

stamp="${DEVENV_STATE:-$DEVENV_ROOT/.devenv/state}/coldlogic-openspec"
# Any skill, not a named one: a later openspec may rename them. The tests
# follow the links, so links left dangling read as absent, and so does the
# pattern itself when nothing matches. Not compgen: the bash that
# writeShellApplication uses is built without it.
present() {
  local f
  for f in .claude/skills/openspec*/SKILL.md; do
    if [ -e "$f" ] && [ -r "$f" ]; then return 0; fi
  done
  return 1
}
had=""
if present; then had=1; fi
if [ -n "$had" ] && [ "$(cat -- "$stamp" 2>/dev/null || true)" = "$want" ]; then
  forget openspec-files
  exit 0
fi

# Without the directory there is no way to keep openspec out of the home, and
# without the configuration it would write another set of skills, so it isn't
# run. A run counts only if the skills are then here: one that succeeded
# somewhere else must not write the stamp.
out=""
ok=""
scratch=$(mktemp -d 2>/dev/null) || scratch=""
if [ -n "$scratch" ]; then
  trap 'rm -rf -- "$scratch"' EXIT
  if mkdir -p -- "$scratch/config/openspec" 2>/dev/null &&
    printf '%s\n' "$config" 2>/dev/null >"$scratch/config/openspec/config.json" &&
    out=$(XDG_CONFIG_HOME="$scratch/config" XDG_DATA_HOME="$scratch/data" XDG_STATE_HOME="$scratch/state" \
    DO_NOT_TRACK=1 OPENSPEC_TELEMETRY=0 OPENSPEC_NO_UPDATE_CHECK=1 \
    openspec init --tools claude --scope project --no-animation </dev/null 2>&1) && present; then
    ok=1
  fi
fi

if [ -n "$ok" ]; then
  if mkdir -p -- "$(dirname -- "$stamp")" 2>/dev/null; then
    printf '%s\n' "$want" 2>/dev/null >"$stamp" || true
  fi
  forget openspec-files
elif [ -n "$had" ]; then
  notice openspec-files "coldlogic: OpenSpec's Claude Code skills may be out of date; enter the shell from a terminal, outside a Claude Code session, to regenerate them"
else
  detail=$(printf '%s\n' "$out" | grep -m1 '^Failed' || true)
  notice openspec-files "coldlogic: couldn't generate OpenSpec's Claude Code skills; enter the shell from a terminal, outside a Claude Code session${detail:+$'\n'$detail}"
fi
exit 0
