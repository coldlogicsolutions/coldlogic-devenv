#!/usr/bin/env bash
# Tests for openspec-files.sh, run when packages/openspec-files.nix builds:
#
#   bash packages/openspec-files-test.sh packages/openspec-files.sh packages/session-shell.sh
#
# openspec is a stub, first on PATH, that records how it was called and
# writes what $STUB_MODE says; the real one never runs here.
# coldlogic-session-shell is the real script. Each run of the script gets a
# clean environment (env -i). Needs git and GNU coreutils on PATH, and no
# sandbox or session. The script runs under the bash that runs this file: the
# build's is pkgs.runtimeShell, the installed script's own, which lacks some
# builtins (compgen) that an interactive bash has.
set -eu

script="$(cd "$(dirname "${1:?usage: openspec-files-test.sh <openspec-files.sh> <session-shell.sh>}")" && pwd)/$(basename "$1")"
session_shell="$(cd "$(dirname "${2:?usage: openspec-files-test.sh <openspec-files.sh> <session-shell.sh>}")" && pwd)/$(basename "$2")"
root="$(cd "$(mktemp -d)" && pwd -P)"
cleanup() { rm -rf "$root"; }
trap cleanup EXIT

# The git this file runs itself: no user or system configuration.
export HOME="$root/home"
export GIT_CONFIG_NOSYSTEM=1
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CEILING_DIRECTORIES="$root"
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
mkdir -p "$HOME" "$root/bin" "$root/tmp"

# The Nix sandbox has no /usr/bin/env, so the stubs name bash by path.
cat >"$root/bin/coldlogic-session-shell" <<EOF
#!$BASH
exec "$BASH" "$session_shell" "\$@"
EOF
printf '#!%s\n' "$BASH" >"$root/bin/openspec"
cat >>"$root/bin/openspec" <<'EOF'
{
  echo "args=$*"
  for v in XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME DO_NOT_TRACK OPENSPEC_TELEMETRY OPENSPEC_NO_UPDATE_CHECK; do
    echo "$v=${!v:-}"
  done
  if [ -n "${XDG_DATA_HOME:-}" ] && [ -d "$(dirname -- "$XDG_DATA_HOME")" ]; then
    echo "scratch_exists=yes"
  fi
  echo "config=$(cat "${XDG_CONFIG_HOME:-/nonexistent}/openspec/config.json" 2>/dev/null)"
} >>"$STUB_LOG"
case "$STUB_MODE" in
  write)
    mkdir -p .agents/skills/openspec .agents/skills/openspec-explore .claude/skills
    echo x >.agents/skills/openspec/SKILL.md
    echo x >.agents/skills/openspec-explore/SKILL.md
    echo "claude own-files" >.agents/skills/.openspec-target
    ln -sfn ../../.agents/skills/openspec .claude/skills/openspec
    ln -sfn ../../.agents/skills/openspec-explore .claude/skills/openspec-explore
    ;;
  strays)
    mkdir -p .agents/skills/openspec-explore
    echo x >.agents/skills/openspec-explore/SKILL.md
    echo "Failed to set up Claude Code: EPERM: operation not permitted, mkdir '.claude/skills'"
    exit 1
    ;;
  fail)
    echo "Failed: stub"
    exit 1
    ;;
  nothing) ;;
esac
EOF
chmod +x "$root/bin/coldlogic-session-shell" "$root/bin/openspec"

NEW=('/.claude/skills/openspec*' '/.agents/skills/openspec*' /.agents/skills/.openspec-target)
OLD=('/.claude/skills/openspec-*/' /.claude/commands/opsx/)
WHOLE=('/.claude/skills/openspec*' /.agents/)
NOTE="coldlogic: OpenSpec's Claude Code skills aren't generated here"
FAILED="coldlogic: couldn't generate OpenSpec's Claude Code skills; enter the shell from a terminal, outside a Claude Code session"
STALE="coldlogic: OpenSpec's Claude Code skills may be out of date"

passed=0
failed=0
n=0
code=0
out=""
err=""

# fresh [<ignore line>...]: a new project $p, committed, with those lines in
# its .gitignore.
fresh() {
  n=$((n + 1))
  case_dir="$root/case$n"
  p="$case_dir/p"
  state="$case_dir/state"
  log="$case_dir/log"
  stamp="$state/coldlogic-openspec"
  mkdir -p "$p/openspec"
  : >"$log"
  cd "$p"
  git -c init.defaultBranch=main init -q
  echo "schema: spec-driven" >openspec/config.yaml
  : >.gitignore
  [ "$#" = 0 ] || printf '%s\n' "$@" >.gitignore
  git add -A
  git commit -qm base
}

# run_args [VAR=value...] -- <args...>: runs the script with only those
# variables and the defaults here, and sets $code, $out (stdout) and $err
# (stderr). run is the same with one argument, the store path.
run_args() {
  local vars=()
  while [ "$1" != -- ]; do
    vars+=("$1")
    shift
  done
  shift
  code=0
  env -i PATH="$root/bin:$PATH" HOME="$HOME" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null \
    GIT_CEILING_DIRECTORIES="$root" DEVENV_ROOT="$p" DEVENV_STATE="$state" TMPDIR="$root/tmp" \
    STUB_LOG="$log" STUB_MODE=write ${vars[@]+"${vars[@]}"} \
    "$BASH" "$script" "$@" >"$root/.out" 2>"$root/.err" || code=$?
  out="$(cat "$root/.out")"
  err="$(cat "$root/.err")"
}
run() {
  if [ "${!#}" = -- ]; then
    run_args "$@" /nix/store/one
  else
    run_args "$@"
  fi
}

check() {
  name="$1"
  shift
  if "$@"; then
    passed=$((passed + 1))
    echo "ok   $name"
  else
    failed=$((failed + 1))
    echo "FAIL $name (exit $code; out '$out'; err '$err'; log: $(tr '\n' ';' <"$log"))"
  fi
}

# ok: exit 0 and nothing on stdout.
ok() { [ "$code" = 0 ] && [ -z "$out" ]; }
quiet() { ok && [ -z "$err" ]; }
one_line() { ok && [ -n "$err" ] && [ "$(printf '%s\n' "$err" | wc -l)" -eq 1 ]; }
err_starts() { case "$err" in "$1"*) return 0 ;; *) return 1 ;; esac }
err_has() { case "$err" in *"$1"*) return 0 ;; *) return 1 ;; esac }
noted() { one_line && err_starts "$NOTE" && err_has scripts/adopt.sh && ! err_has "git tracks" && ! err_has untracks; }
# noted_tracked <path>: the line for a project that tracks <path>.
noted_tracked() {
  one_line && err_starts "$NOTE: git tracks files" && err_has "such as $1;" &&
    err_has "scripts/adopt.sh untracks them (they stay on disk)"
}
# printed <text>: exit 0 and exactly <text> on stderr.
printed() { ok && [ "$err" = "$1" ]; }
ran() { grep -q '^args=' "$log"; }
not_ran() { ! ran; }
has_line() { grep -qxF -- "$1" "$log"; }
value() { sed -n "s/^$1=//p" "$log"; }
# stamped <store path>: the stamp is that path, then the configuration the
# last run of openspec was given.
stamped() {
  [ "$(sed -n 1p "$stamp" 2>/dev/null)" = "$1" ] &&
    [ "$(sed -n 2p "$stamp")" = "$(value config | tail -n 1)" ] &&
    [ "$(wc -l <"$stamp")" = 2 ]
}
stamp_path() { [ "$(sed -n 1p "$stamp" 2>/dev/null)" = "$1" ]; }
unstamped() { [ ! -e "$stamp" ]; }
reset_log() { : >"$log"; }

# --- The opt-in check ------------------------------------------------------

fresh "${NEW[@]}"
rm openspec/config.yaml
run --
check "(a) no openspec/config.yaml: quiet" quiet
check "(a) ... openspec doesn't run" not_ran

fresh
run --
check "(b) nothing ignored: quiet" quiet
check "(b) ... openspec doesn't run" not_ran

fresh "${OLD[@]}"
cp .gitignore "$case_dir/gitignore.before"
run --
check "(c) the older lines: one line naming adopt.sh" noted
check "(c) ... openspec doesn't run" not_ran
check "(c) ... .gitignore is unchanged" cmp -s .gitignore "$case_dir/gitignore.before"

fresh "${OLD[@]}"
mkdir -p .agents/skills/openspec-explore .claude/skills
echo x >.agents/skills/openspec-explore/SKILL.md
ln -s ../../.agents/skills/openspec-explore .claude/skills/openspec-explore
cp .gitignore "$case_dir/gitignore.before"
run --
check "(d) the older lines, with the links in place: one line naming adopt.sh" noted
check "(d) ... openspec doesn't run" not_ran
check "(d) ... .gitignore is unchanged" cmp -s .gitignore "$case_dir/gitignore.before"

# --- A run, the stamp and presence -----------------------------------------

fresh "${NEW[@]}"
run --
check "(e) the new lines: quiet" quiet
check "(e) ... openspec runs, at project scope" \
  has_line "args=init --tools claude --scope project --no-animation"
check "(e) ... DO_NOT_TRACK" has_line DO_NOT_TRACK=1
check "(e) ... OPENSPEC_TELEMETRY" has_line OPENSPEC_TELEMETRY=0
check "(e) ... OPENSPEC_NO_UPDATE_CHECK" has_line OPENSPEC_NO_UPDATE_CHECK=1
check "(e) ... its temporary directory exists while it runs" has_line scratch_exists=yes
scratch="$(dirname -- "$(value XDG_DATA_HOME)")"
check "(e) ... config, data and state are under one directory" [ \
  "$(value XDG_CONFIG_HOME):$(value XDG_DATA_HOME):$(value XDG_STATE_HOME)" = \
  "$scratch/config:$scratch/data:$scratch/state" ]
check "(e) ... a directory in the temporary one, not the home or the project" \
  [ "$(dirname -- "$scratch")" = "$root/tmp" ]
check "(e) ... which is gone afterwards" [ ! -e "$scratch" ]
check "(e) ... and nothing is left beside it" [ -z "$(ls -A "$root/tmp")" ]
check "(e) ... the stamp is written" stamped /nix/store/one
check "(e) ... git status shows nothing" [ -z "$(git status --porcelain)" ]

reset_log
run --
check "(f) again, with the links in place: quiet" quiet
check "(f) ... openspec doesn't run" not_ran
check "(f) ... the stamp is kept" stamp_path /nix/store/one

reset_log
run -- /nix/store/two
check "(g) openspec upgraded, with the links in place: quiet" quiet
check "(g) ... openspec runs" ran
check "(g) ... the stamp is the new one" stamped /nix/store/two

reset_log
rm -r .agents
run -- /nix/store/two
check "(h) links left dangling: quiet" quiet
check "(h) ... openspec runs" ran

fresh "${WHOLE[@]}"
run --
check "(i) all of .agents ignored: quiet" quiet
check "(i) ... openspec runs" ran
check "(i) ... the stamp is written" stamped /nix/store/one

# --- Not opted in, part two ------------------------------------------------

fresh "${NEW[@]}"
mkdir -p .agents/skills/openspec-explore
echo x >.agents/skills/openspec-explore/SKILL.md
git add -f .agents/skills/openspec-explore/SKILL.md
git commit -qm tracked
run --
check "(j) a tracked skill: one line naming it" noted_tracked .agents/skills/openspec-explore/SKILL.md
check "(j) ... openspec doesn't run" not_ran
check "(j) ... git status shows nothing" [ -z "$(git status --porcelain)" ]

fresh "${OLD[@]}"
mkdir -p .claude/skills/openspec-mine .agents/skills/openspec-mine
echo x >.claude/skills/openspec-mine/SKILL.md
echo x >.agents/skills/openspec-mine/SKILL.md
git add -f .claude/skills/openspec-mine/SKILL.md .agents/skills/openspec-mine/SKILL.md
git commit -qm mine
run --
check "(j2) its own openspec* skills tracked, the older lines: one line naming the first" \
  noted_tracked .agents/skills/openspec-mine/SKILL.md
check "(j2) ... openspec doesn't run" not_ran
check "(j2) ... git status shows nothing" [ -z "$(git status --porcelain)" ]
sess=(CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=s1 COLDLOGIC_SESSION_ROOT="$p")
run "${sess[@]}" --
check "(j3) in a session: one line naming the first" noted_tracked .agents/skills/openspec-mine/SKILL.md
check "(j3) ... under the same key" [ -e "$state/coldlogic-notices/openspec-ignore" ]
run "${sess[@]}" --
check "(j3) ... then quiet" quiet

fresh
mkdir -p .claude/skills/openspec-explore
echo x >.claude/skills/openspec-explore/SKILL.md
git add -A
git commit -qm tracked
run --
check "(j4) a tracked skill, nothing ignored: quiet" quiet

fresh "${NEW[@]}"
mkdir -p .agents/skills/openspec-a$'\n'b
echo x >.agents/skills/openspec-a$'\n'b/SKILL.md
git add -f .agents
git commit -qm newline
run --
check "(j5) a newline in a tracked path: still one line" one_line
check "(j5) ... saying it's tracked" err_starts "$NOTE: git tracks files"

fresh '/.claude/skills/openspec*'
run --
check "(k) nothing under .agents ignored: one line naming adopt.sh" noted
check "(k) ... openspec doesn't run" not_ran

fresh /.agents/
run --
check "(l) only .agents ignored: quiet" quiet
check "(l) ... openspec doesn't run" not_ran

# A git whose ls-files fails partway, and is the real one otherwise.
git_bin="$(command -v git)"
mkdir "$root/badgit"
# shellcheck disable=SC2016 # expanded by the script it writes
printf '#!%s\nif [ "$1" = ls-files ]; then echo .agents/skills/openspec-x; exit 128; fi\nexec "%s" "$@"\n' \
  "$BASH" "$git_bin" >"$root/badgit/git"
chmod +x "$root/badgit/git"
fresh "${NEW[@]}"
run PATH="$root/badgit:$root/bin:$PATH" --
check "(l2) git ls-files fails, the new lines: quiet" quiet
check "(l2) ... openspec doesn't run" not_ran
check "(l2) ... no stamp" unstamped
fresh "${OLD[@]}"
run PATH="$root/badgit:$root/bin:$PATH" --
check "(l2) git ls-files fails, the older lines: quiet" quiet
check "(l2) ... openspec doesn't run" not_ran

# --- Failures ---------------------------------------------------------------

fresh "${NEW[@]}"
run STUB_MODE=strays --
check "(m) a run that fails partway: the warning and its reason" printed \
  "$FAILED"$'\n'"Failed to set up Claude Code: EPERM: operation not permitted, mkdir '.claude/skills'"
check "(m) ... openspec ran" ran
check "(m) ... no stamp" unstamped
check "(m) ... what it wrote is left" [ -f .agents/skills/openspec-explore/SKILL.md ]
check "(m) ... the temporary directory is gone" [ -z "$(ls -A "$root/tmp")" ]

fresh "${NEW[@]}"
run --
run STUB_MODE=fail -- /nix/store/two
check "(n) a failed upgrade: exit 0" ok
check "(n) ... may be out of date" err_starts "$STALE"
check "(n) ... the old stamp is kept" stamped /nix/store/one

fresh "${NEW[@]}"
run STUB_MODE=nothing --
check "(o) a run that wrote nothing here: exit 0" ok
check "(o) ... openspec ran" ran
check "(o) ... couldn't generate" err_starts "$FAILED"
check "(o) ... no stamp" unstamped

fresh "${NEW[@]}"
run OPENSPEC_SKILLS_SCOPE=global --
check "(p) OPENSPEC_SKILLS_SCOPE=global: quiet" quiet
check "(p) ... still at project scope" \
  has_line "args=init --tools claude --scope project --no-animation"

fresh "${NEW[@]}"
run TMPDIR="$case_dir/missing" --
check "(q) no temporary directory: exit 0" ok
check "(q) ... openspec doesn't run" not_ran
check "(q) ... couldn't generate" err_starts "$FAILED"
check "(q) ... no stamp" unstamped

# --- Sessions ---------------------------------------------------------------

fresh "${NEW[@]}"
run CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=s1 COLDLOGIC_SESSION_ROOT="$case_dir" --
check "(r) a session from another checkout: quiet" quiet
check "(r) ... openspec doesn't run" not_ran
check "(r) ... nothing under .claude" [ ! -e .claude ]
check "(r) ... nothing under .agents" [ ! -e .agents ]

fresh "${NEW[@]}"
sess=(CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=s1 COLDLOGIC_SESSION_ROOT="$p")
run "${sess[@]}" STUB_MODE=fail --
check "(s) a failure in the session's own checkout: exit 0" ok
check "(s) ... couldn't generate" err_starts "$FAILED"
run "${sess[@]}" STUB_MODE=fail --
check "(s) ... then quiet" quiet

fresh "${OLD[@]}"
sess=(CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=s1 COLDLOGIC_SESSION_ROOT="$p")
run "${sess[@]}" --
check "(t) the older lines in a session: one line naming adopt.sh" noted
run "${sess[@]}" --
check "(t) ... then quiet" quiet
printf '%s\n' "${NEW[@]}" >>.gitignore
git commit -qam lines
run "${sess[@]}" --
check "(t2) the lines added: quiet" quiet
check "(t2) ... openspec runs" ran
check "(t2) ... the notice's record is gone" [ ! -e "$state/coldlogic-notices/openspec-ignore" ]

fresh "${NEW[@]}"
run_args --
check "(u) no argument: exit 2" [ "$code" = 2 ]
check "(u) ... openspec doesn't run" not_ran

# --- Presence ---------------------------------------------------------------

fresh "${NEW[@]}"
run --
check "(v) a first run: quiet" quiet
check "(v) ... the stamp is written" stamped /nix/store/one
run --
check "(v) the next: quiet" quiet
check "(v) ... openspec ran once in all" [ "$(grep -c '^args=' "$log")" = 1 ]

# --- The configuration ------------------------------------------------------

fresh "${NEW[@]}"
run --
check "(y) openspec gets the module's configuration" \
  grep -qE '^config=\{"profile":"custom","delivery":"skills","workflows":\[("[a-z-]+",?){12}\]\}$' "$log"
cp "$stamp" "$case_dir/stamp"
printf '/nix/store/one\n' >"$stamp"
reset_log
run --
check "(y) an older stamp, of the store path alone: openspec runs" ran
check "(y) ... and the stamp is the new form" cmp -s "$stamp" "$case_dir/stamp"
printf '/nix/store/one\n%s\n' '{"profile":"custom","delivery":"skills","workflows":["propose"]}' >"$stamp"
reset_log
run --
check "(y) a stamp with another list: openspec runs" ran
check "(y) ... and the stamp is the new one" cmp -s "$stamp" "$case_dir/stamp"

# mktemp answering with a regular file stands for a directory that can't be
# written.
fresh "${NEW[@]}"
mkdir "$case_dir/bin"
printf '#!%s\n: >"%s"\necho "%s"\n' "$BASH" "$case_dir/blocked" "$case_dir/blocked" >"$case_dir/bin/mktemp"
chmod +x "$case_dir/bin/mktemp"
run PATH="$case_dir/bin:$root/bin:$PATH" --
check "(z) the configuration can't be written: exit 0" ok
check "(z) ... openspec doesn't run" not_ran
check "(z) ... couldn't generate" err_starts "$FAILED"
check "(z) ... no stamp" unstamped

fresh "${NEW[@]}"
mkdir -p .claude/skills/mine
echo x >.claude/skills/mine/SKILL.md
git add -A
git commit -qm mine
run STUB_MODE=nothing --
check "(w) only the project's own skill: couldn't generate" err_starts "$FAILED"
check "(w) ... no stamp" unstamped

if [ "$(id -u)" = 0 ]; then
  echo "skip (x): root reads a file whatever its mode"
else
  fresh "${NEW[@]}"
  run --
  chmod 000 .agents/skills/openspec/SKILL.md .agents/skills/openspec-explore/SKILL.md
  reset_log
  run STUB_MODE=nothing --
  check "(x) skills that can't be read: openspec runs" ran
  check "(x) ... couldn't generate" err_starts "$FAILED"
fi

check "nothing was written to the home" [ -z "$(find "$HOME" -mindepth 1)" ]

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
