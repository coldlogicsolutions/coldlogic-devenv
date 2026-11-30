#!/usr/bin/env bash
# Tests for devenv-wrapper.sh and runtime-dir-restore.sh, run when
# packages/devenv-wrapper.nix builds:
#
#   bash packages/devenv-wrapper-test.sh packages/devenv-wrapper.sh packages/session-shell.sh packages/runtime-dir-restore.sh
#
# Needs bash and coreutils only. A stand-in for the real devenv logs what it
# was given; nothing runs the real one. Every wrapper under test is a copy of
# the script, started by its path, so BASH_SOURCE is what PATH would give.
#
# The stand-in's body is single-quoted on purpose: it expands when the
# stand-in runs, not when it is written.
# shellcheck disable=SC2016
set -eu

# Also run by hand inside a session, which sets these.
unset CLAUDECODE COLDLOGIC_DEVENV_SESSION COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR COLDLOGIC_DEVENV_WRAPPERS_RUN XDG_RUNTIME_DIR mkdir_bin chmod_bin session_shell_bin runtime_base coldlogic_runtime_base

usage="usage: devenv-wrapper-test.sh <devenv-wrapper.sh> <session-shell.sh> <runtime-dir-restore.sh>"
abs() { printf '%s/%s\n' "$(cd "$(dirname "$1")" && pwd)" "$(basename "$1")"; }
script="$(abs "${1:?$usage}")"
session_shell="$(abs "${2:?$usage}")"
restore="$(abs "${3:?$usage}")"
root="$(mktemp -d)"
root="$(cd "$root" && pwd -P)"
trap 'rm -rf "$root"' EXIT

# Not the module's value (runtime-base.nix), so a script that spells the base
# out itself fails.
test_base=scratch/base/run

bash_bin="$(command -v bash)"
timeout_bin="$(command -v timeout)"
mkdir_abs="$(command -v mkdir)"
chmod_abs="$(command -v chmod)"
stat_abs="$(command -v stat)"
passed=0
failed=0
n=0
code=0

# install_wrapper <dir>: the script as <dir>/devenv.
install_wrapper() {
  mkdir -p "$1"
  {
    printf '#!%s\n' "$bash_bin"
    tail -n +2 "$script"
  } >"$1/devenv"
  chmod +x "$1/devenv"
}

# write_exe <file> <body>: an executable bash script. Builtins only, so it
# works with any PATH.
write_exe() {
  printf '#!%s\n%s\n' "$bash_bin" "$2" >"$1"
  chmod +x "$1"
}

# The stand-in devenv. `restored=` is XDG_RUNTIME_DIR after the fragment.
# GNU stat is tried first, then BSD's.
stub='
xdg="${XDG_RUNTIME_DIR-unset}"
{
  echo ran
  for a in "$@"; do echo "arg=<$a>"; done
  echo "xdg=$xdg"
  echo "record=${COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR-unset-variable}"
  echo "wrappers=${COLDLOGIC_DEVENV_WRAPPERS_RUN-unset}"
  echo "path=$PATH"
  echo "cwd=$PWD"
  if [ -d "$STUB_BASE" ]; then
    echo "mode=$("$STUB_STAT" -c %a "$STUB_BASE" 2>/dev/null || "$STUB_STAT" -f %Lp "$STUB_BASE")"
  fi
} >>"$STUB_LOG/devenv"
while IFS= read -r l || [ -n "$l" ]; do printf "%s\n" "$l"; done >"$STUB_LOG/stdin"
echo devenv-stdout
echo devenv-stderr >&2
if [ -n "${STUB_RESTORE:-}" ]; then
  coldlogic_runtime_base="$STUB_BASE_REL"
  . "$STUB_RESTORE"
  echo "restored=${XDG_RUNTIME_DIR-unset}" >>"$STUB_LOG/devenv"
fi
exit "${STUB_DEVENV_EXIT:-0}"'

fresh() {
  n=$((n + 1))
  case_dir="$root/case$n"
  mkdir -p "$case_dir/home" "$case_dir/real/bin" "$case_dir/log" "$case_dir/work"
  home="$case_dir/home"
  base="$home/$test_base"
  install_wrapper "$case_dir/wrap/bin"
  write_exe "$case_dir/real/bin/devenv" "$stub"
  write_exe "$case_dir/session-shell" "exec '$bash_bin' '$session_shell' \"\$@\""
  entry="$case_dir/wrap/bin/devenv"
  path="$case_dir/wrap/bin:$case_dir/real/bin"
  stdin_file=/dev/null
  extra=()
  drop=()
  cd "$case_dir"
}

# run <args...>: the wrapper at $entry, with $path, the case's $extra
# variables and without those in $drop. Sets $code; the streams go to
# log/stdout and log/stderr. The timeout turns a loop into a failure.
run() {
  code=0
  rm -f "$case_dir/log/devenv"
  (
    cd "$case_dir/work"
    export HOME="$home" STUB_LOG="$case_dir/log" STUB_STAT="$stat_abs" STUB_BASE="$base" STUB_BASE_REL="$test_base"
    export runtime_base="$test_base" mkdir_bin="$mkdir_abs" chmod_bin="$chmod_abs" session_shell_bin="$case_dir/session-shell"
    for kv in ${extra[@]+"${extra[@]}"}; do
      export "${kv?}"
    done
    for v in ${drop[@]+"${drop[@]}"}; do
      unset "$v"
    done
    export PATH="$path"
    "$timeout_bin" 20 "$entry" "$@" <"$stdin_file" >"$case_dir/log/stdout" 2>"$case_dir/log/stderr"
  ) || code=$?
}

check() {
  name="$1"
  shift
  if "$@"; then
    passed=$((passed + 1))
    echo "ok   $name"
  else
    failed=$((failed + 1))
    echo "FAIL $name (exit $code)"
    for f in "$case_dir"/log/*; do
      [ -f "$f" ] || continue
      echo "     ${f##*/}: $(tr '\n' '|' <"$f")"
    done
  fi
}

# Log helpers, with bash builtins: the build has no grep.
has() {
  local l
  [ -f "$case_dir/log/$1" ] || return 1
  while IFS= read -r l; do
    if [ "$l" = "$2" ]; then return 0; fi
  done <"$case_dir/log/$1"
  return 1
}
runs() {
  local l count=0
  if [ -f "$case_dir/log/devenv" ]; then
    while IFS= read -r l; do
      if [ "$l" = ran ]; then count=$((count + 1)); fi
    done <"$case_dir/log/devenv"
  fi
  [ "$count" = "$1" ]
}
exits() { [ "$code" = "$1" ]; }
xdg() { has devenv "xdg=$1"; }
record() { has devenv "record=$1"; }
no_record() { record unset-variable; }
mode() { has devenv "mode=$1"; }
mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
no_base() { [ ! -e "$base" ] && [ ! -L "$base" ]; }
# is <log> <text>: the log is exactly that text (trailing newlines aside).
is() { [ "$(<"$case_dir/log/$1")" = "$2" ]; }
args_are() {
  local l got=""
  while IFS= read -r l; do
    case "$l" in
      arg=*) got="${got:+$got
}$l" ;;
    esac
  done <"$case_dir/log/devenv"
  [ "$got" = "$1" ]
}
# complains <text>: stderr is one coldlogic: line naming <text>, then the
# stand-in's own line.
complains() {
  local all
  all="$(<"$case_dir/log/stderr")"
  [[ $all == "coldlogic: "*"$1"*$'\n'devenv-stderr ]] && [ "$(wc -l <"$case_dir/log/stderr")" -eq 2 ]
}
only_devenv_spoke() { is stdout devenv-stdout && is stderr devenv-stderr; }

# --- in a session ---------------------------------------------------------

# A new harness worktree's first shell.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
run shell
check "(a) session: devenv sees the base" xdg "$base"
check "(a) ... and the original is recorded" record set:/orig
check "(a) ... and only devenv prints" only_devenv_spoke
check "(a) ... once" runs 1
check "(a) ... with the wrapper listed" has devenv "wrappers=$entry"

# The variable is unset.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1)
run shell
check "(b) unset: devenv sees the base" xdg "$base"
check "(b) ... and the record is unset" record unset

# Empty before, empty after.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=)
run shell
check "(c) empty: devenv sees the base" xdg "$base"
check "(c) ... and the record is set:" record set:

# A session the claude wrapper didn't start; The devenv wrapper (generated-files).
fresh
extra=(CLAUDECODE=1 XDG_RUNTIME_DIR=/orig)
run shell
check "(d) CLAUDECODE alone: devenv sees the base" xdg "$base"
check "(d) ... and the original is recorded" record set:/orig

# --- the record -----------------------------------------------------------

# A shell that didn't restore.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 "XDG_RUNTIME_DIR=$base" COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR=set:/orig)
run shell
check "(e) nested, not restored: the record is kept" record set:/orig
check "(e) ... and devenv sees the base" xdg "$base"
extra=(COLDLOGIC_DEVENV_SESSION=1 "XDG_RUNTIME_DIR=$base" COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR=unset)
run shell
check "(e) ... a record of unset too" record unset

# A value changed since the record.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/b COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR=set:/a)
run shell
check "(f) changed since: the record is the new value" record set:/b
extra=(COLDLOGIC_DEVENV_SESSION=1 COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR=set:/a)
run shell
check "(f) ... unset since: the record is unset" record unset

# The override was the caller's own value.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 "XDG_RUNTIME_DIR=$base")
run shell
check "(g) the base is the caller's own: recorded" record "set:$base"

# A record that can't be read.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 "XDG_RUNTIME_DIR=$base" COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR=garbage)
run shell
check "(h) malformed record: replaced" record "set:$base"

# --- outside a session ----------------------------------------------------

# A terminal; Nothing made.
fresh
extra=(XDG_RUNTIME_DIR=/orig)
run shell
check "(i) terminal, set: unchanged" xdg /orig
check "(i) ... no record" no_record
check "(i) ... no base" no_base
check "(i) ... only devenv prints" only_devenv_spoke
extra=(XDG_RUNTIME_DIR=)
run shell
check "(i) terminal, empty: unchanged" xdg ""
check "(i) ... no record" no_record
check "(i) ... no base" no_base
extra=()
run shell
check "(i) terminal, unset: unchanged" xdg unset
check "(i) ... no record" no_record
check "(i) ... no base" no_base

# The claude wrapper's refresh: both variables cleared, a record left over.
fresh
extra=(XDG_RUNTIME_DIR=/orig COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR=set:/old)
run tasks run devenv:files
check "(j) terminal with a record: the variable is unchanged" xdg /orig
check "(j) ... and so is the record" record set:/old

fresh
mkdir -p "$base"
chmod 755 "$base"
extra=(XDG_RUNTIME_DIR=/orig)
run shell
check "(j2) terminal with a base: its mode is unchanged" mode 755

# No home directory.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
drop=(HOME)
run shell
check "(k) no HOME: unchanged" xdg /orig
check "(k) ... no record" no_record
drop=()
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig HOME=)
run shell
check "(k) empty HOME: unchanged" xdg /orig
check "(k) ... no record" no_record

# --- the base -------------------------------------------------------------
# A directory owned by another user can't be made in the build, so -O has no
# case.

# A first run.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
run shell
check "(l) missing base: made with mode 700" mode 700

# A base made by an older version.
fresh
mkdir -p "$base"
chmod 755 "$base"
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
run shell
check "(m) base with mode 755: 700 when devenv runs" mode 700
check "(m) ... and used" xdg "$base"

# A link in its place.
fresh
mkdir -p "$(dirname "$base")" "$case_dir/elsewhere"
chmod 755 "$case_dir/elsewhere"
ln -s "$case_dir/elsewhere" "$base"
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
run shell
check "(n) base is a link: unchanged" xdg /orig
check "(n) ... no record" no_record
check "(n) ... one line naming it" complains "$base"
check "(n) ... and the target's mode is untouched" [ "$(mode_of "$case_dir/elsewhere")" = 755 ]

fresh
mkdir -p "$(dirname "$base")"
ln -s "$case_dir/nowhere" "$base"
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
run shell
check "(n2) base is a dangling link: unchanged" xdg /orig
check "(n2) ... no record" no_record
check "(n2) ... one line naming it" complains "$base"
check "(n2) ... and the target isn't made" [ ! -e "$case_dir/nowhere" ]

fresh
mkdir -p "$(dirname "$base")"
: >"$base"
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
run shell
check "(o) base is a file: unchanged" xdg /orig
check "(o) ... no record" no_record
check "(o) ... one line naming it" complains "$base"

# mkdir and chmod failing.
fresh
write_exe "$case_dir/fail" 'echo noise >&2; exit 1'
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig "mkdir_bin=$case_dir/fail")
run shell
check "(p) mkdir fails: unchanged" xdg /orig
check "(p) ... no record" no_record
check "(p) ... one line naming the failure" complains "mkdir failed"
mkdir -p "$base"
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig "chmod_bin=$case_dir/fail")
run shell
check "(p) chmod fails: unchanged" xdg /orig
check "(p) ... no record" no_record
check "(p) ... one line naming the failure" complains "chmod 700 failed"

# --- finding the real devenv ----------------------------------------------

# Its directory is on PATH twice.
fresh
path="$case_dir/wrap/bin:$case_dir/wrap/bin:$case_dir/real/bin"
run shell
check "(q) listed twice: devenv ran once" runs 1
fresh
mkdir -p "$case_dir/profile"
ln -s "$case_dir/wrap/bin" "$case_dir/profile/bin"
path="$case_dir/wrap/bin:$case_dir/profile/bin:$case_dir/real/bin"
run shell
check "(q) direct, then through a link: devenv ran once" runs 1
path="$case_dir/profile/bin:$case_dir/wrap/bin:$case_dir/real/bin"
entry="$case_dir/profile/bin/devenv"
run shell
check "(q) through a link, then direct: devenv ran once" runs 1

# Two module versions' wrappers.
fresh
install_wrapper "$case_dir/wrap2/bin"
a="$case_dir/wrap/bin/devenv"
b="$case_dir/wrap2/bin/devenv"
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig)
path="$case_dir/wrap/bin:$case_dir/wrap2/bin:$case_dir/real/bin"
run shell
check "(r) two wrappers: devenv ran once" runs 1
check "(r) ... both listed" has devenv "wrappers=$a:$b"
check "(r) ... the original recorded" record set:/orig
check "(r) ... and the base seen" xdg "$base"
path="$case_dir/wrap2/bin:$case_dir/wrap/bin:$case_dir/real/bin"
entry="$b"
run shell
check "(r) the other order: devenv ran once" runs 1
check "(r) ... both listed" has devenv "wrappers=$b:$a"
check "(r) ... the original recorded" record set:/orig

# A nested call after two wrappers.
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig "COLDLOGIC_DEVENV_WRAPPERS_RUN=$a:$b")
run shell
check "(s) nested after two wrappers: devenv ran once" runs 1
check "(s) ... and the list didn't grow" has devenv "wrappers=$a:$b"

# An empty entry is not the current directory.
fresh
write_exe "$case_dir/work/devenv" 'echo ran >"$STUB_LOG/wrong"'
for p in ":$case_dir/real/bin" "$case_dir/wrap/bin::$case_dir/real/bin"; do
  path="$p"
  run shell
  check "(t) empty PATH entry ($p): the working directory's is not run" [ ! -e "$case_dir/log/wrong" ]
  check "(t) ... the real one is" runs 1
done

# A non-executable file and a directory named devenv are skipped.
fresh
mkdir -p "$case_dir/noexec" "$case_dir/isdir/devenv"
: >"$case_dir/noexec/devenv"
path="$case_dir/wrap/bin:$case_dir/noexec:$case_dir/isdir:$case_dir/real/bin"
run shell
check "(t2) non-executable and directory skipped: devenv ran" runs 1

# No devenv.
fresh
path="$case_dir/wrap/bin"
extra=(COLDLOGIC_DEVENV_SESSION=1)
run shell
check "(u) no devenv: exit 127" exits 127
check "(u) ... says so" is stderr "coldlogic: no devenv found on PATH behind this wrapper ($entry). Install devenv, or add it to PATH."
check "(u) ... nothing started" runs 0
check "(u) ... nothing made" no_base

# The helper can't be run, or fails any other way.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig "session_shell_bin=$case_dir/none")
run shell
check "(v) no helper: unchanged" xdg /orig
check "(v) ... no record" no_record
check "(v) ... no base" no_base
check "(v) ... only devenv prints" only_devenv_spoke
write_exe "$case_dir/crash" 'echo noise; exit 3'
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig "session_shell_bin=$case_dir/crash")
run shell
check "(v) helper exits 3: unchanged" xdg /orig
check "(v) ... only devenv prints" only_devenv_spoke

# --- passthrough ----------------------------------------------------------

# Arguments; Exit code and output; A project's own tooling.
for session in "" 1; do
  fresh
  printf 'line one\nline two\n' >"$case_dir/input"
  stdin_file="$case_dir/input"
  extra=("COLDLOGIC_DEVENV_SESSION=$session" STUB_DEVENV_EXIT=7)
  run shell --quiet -- printf '%s\n' 'a b' '' '*'
  check "(w$session) arguments" args_are "arg=<shell>
arg=<--quiet>
arg=<-->
arg=<printf>
arg=<%s\n>
arg=<a b>
arg=<>
arg=<*>"
  check "(w$session) stdin" is stdin "line one
line two"
  check "(w$session) stdout and stderr" only_devenv_spoke
  check "(w$session) exit code" exits 7
  check "(w$session) working directory" has devenv "cwd=$case_dir/work"
  check "(w$session) PATH" has devenv "path=$path"
done

# --- the restore fragment -------------------------------------------------

# Sources the fragment under `set -eu` in a clean bash and prints the
# variable, the record, then any function or variable name it added. The
# names the probe itself makes are declared before the first listing; `_` and
# bash's own bookkeeping change by themselves.
probe='set -eu
before="" after="" out="" l=""
names() { compgen -v; declare -F; }
before="$(names)"
out="$(. "$1" 2>&1; printf x)"
. "$1"
after="$(names)"
echo "xdg=${XDG_RUNTIME_DIR-unset}"
echo "record=${COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR-unset-variable}"
echo "base=${coldlogic_runtime_base-unset}"
echo "printed=${out%x}"
while IFS= read -r l; do
  case "$l" in
    BASH_* | BASHPID | LINENO | RANDOM | SRANDOM | SECONDS | EPOCH* | PIPESTATUS | FUNCNAME | _) continue ;;
  esac
  case "
$before
" in
    *"
$l
"*) ;;
    *) echo "new=$l" ;;
  esac
done <<<"$after"'

# restore_case <name> <xdg wanted> <record wanted> [VAR=value...]
restore_case() {
  local name="$1" want="xdg=$2
record=$3
base=unset
printed="
  shift 3
  code=0
  env -i HOME="$home" coldlogic_runtime_base="$test_base" "$@" "$bash_bin" -u -c "$probe" probe "$restore" >"$case_dir/log/probe" 2>&1 || code=$?
  check "$name" is probe "$want"
  check "... exit 0" exits 0
}

fresh
R=COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR
restore_case "(x) set: put back" /orig unset-variable "XDG_RUNTIME_DIR=$base" "$R=set:/orig"
restore_case "(x) unset: unset again" unset unset-variable "XDG_RUNTIME_DIR=$base" "$R=unset"
restore_case "(x) empty: empty again" "" unset-variable "XDG_RUNTIME_DIR=$base" "$R=set:"
restore_case "(x) a value holding set: is kept whole" /a/set:b unset-variable "XDG_RUNTIME_DIR=$base" "$R=set:/a/set:b"
restore_case "(x) the base itself: kept" "$base" unset-variable "XDG_RUNTIME_DIR=$base" "$R=set:$base"
# A stale record.
restore_case "(x) not the override: left alone, the record gone" /b unset-variable XDG_RUNTIME_DIR=/b "$R=set:/a"
restore_case "(x) not the override, record unset: the same" /b unset-variable XDG_RUNTIME_DIR=/b "$R=unset"
restore_case "(x) no variable: still none, the record gone" unset unset-variable "$R=set:/a"
restore_case "(x) malformed record: left alone, the record gone" "$base" unset-variable "XDG_RUNTIME_DIR=$base" "$R=garbage"
restore_case "(x) empty record: left alone, the record gone" "$base" unset-variable "XDG_RUNTIME_DIR=$base" "$R="
# A shell the wrapper didn't start.
restore_case "(x) no record: left alone" "$base" unset-variable "XDG_RUNTIME_DIR=$base"
restore_case "(x) nothing set: left alone" unset unset-variable
restore_case "(x) no base: left alone, the record gone" "$home/" unset-variable "XDG_RUNTIME_DIR=$home/" "$R=set:/a" coldlogic_runtime_base=

# --- round trip -----------------------------------------------------------

# The user bus and Rex; Unset before, unset after; Empty before, empty after.
fresh
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig "STUB_RESTORE=$restore")
run shell
check "(y) round trip: the session's own value" has devenv restored=/orig
extra=(COLDLOGIC_DEVENV_SESSION=1 "STUB_RESTORE=$restore")
run shell
check "(y) round trip: unset" has devenv restored=unset
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR= "STUB_RESTORE=$restore")
run shell
check "(y) round trip: empty" has devenv restored=
install_wrapper "$case_dir/wrap2/bin"
path="$case_dir/wrap/bin:$case_dir/wrap2/bin:$case_dir/real/bin"
extra=(COLDLOGIC_DEVENV_SESSION=1 XDG_RUNTIME_DIR=/orig "STUB_RESTORE=$restore")
run shell
check "(y) round trip through two wrappers" has devenv restored=/orig
extra=(XDG_RUNTIME_DIR=/orig "STUB_RESTORE=$restore")
run shell
check "(y) round trip from a terminal" has devenv restored=/orig

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
