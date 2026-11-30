#!/usr/bin/env bash
# Tests for session-env.sh, run when packages/session-env.nix builds:
#
#   bash packages/session-env-test.sh packages/session-env.sh
#
# Needs bash and coreutils only.
#
# The expected line and the probes are single-quoted on purpose: they expand
# in the shell that runs them.
# shellcheck disable=SC2016
set -eu

script="$(cd "$(dirname "${1:?usage: session-env-test.sh <session-env.sh>}")" && pwd)/$(basename "$1")"
root="$(mktemp -d)"
root="$(cd "$root" && pwd -P)"
cleanup() {
  chmod -R u+w "$root" 2>/dev/null || true
  rm -rf "$root"
}
trap cleanup EXIT

bash_bin="$(command -v bash)"
timeout_bin="$(command -v timeout)"
mkdir_bin="$(command -v mkdir)"
chmod_bin="$(command -v chmod)"
sleep_bin="$(command -v sleep)"
dir=/nix/store/abc-coldlogic-devenv/bin
line='case ":${PATH-}:" in *:/nix/store/abc-coldlogic-devenv/bin:*) ;; *) export PATH=/nix/store/abc-coldlogic-devenv/bin${PATH:+:$PATH} ;; esac'
passed=0
failed=0
n=0
code=0
flags=()

fresh() {
  n=$((n + 1))
  case_dir="$root/case$n"
  mkdir -p "$case_dir"
  file="$case_dir/env"
  stdin_file=/dev/null
}

# run [VAR=value...]: the hook with only those variables, a PATH that holds
# nothing, so an external command would fail, and a 5-second limit.
run() {
  code=0
  "$timeout_bin" 5 env -i PATH=/nonexistent "$@" "$bash_bin" ${flags[@]+"${flags[@]}"} "$script" \
    <"$stdin_file" >"$root/.out" 2>"$root/.err" || code=$?
}

check() {
  name="$1"
  shift
  if "$@"; then
    passed=$((passed + 1))
    echo "ok   $name"
  else
    failed=$((failed + 1))
    echo "FAIL $name (exit $code; out '$(<"$root/.out")'; err '$(<"$root/.err")')"
  fi
}

mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
write_exe() {
  printf '#!%s\n%s\n' "$bash_bin" "$2" >"$1"
  chmod +x "$1"
}
# quiet: exit 0 and nothing on either stream.
quiet() { [ "$code" = 0 ] && [ ! -s "$root/.out" ] && [ ! -s "$root/.err" ]; }
nothing_made() { [ -z "$(ls -A "$case_dir")" ]; }
# holds <text>: the file is exactly that text and a newline.
holds() { [ "$(cat "$file"; printf x)" = "$1
x" ]; }

# Every case holds under the options writeShellApplication sets by default too.
for mode in plain strict; do
  flags=()
  [ "$mode" = plain ] || flags=(-euo pipefail)

  # No file to write.
  fresh
  run wrapper_dir="$dir"
  check "($mode a) CLAUDE_ENV_FILE unset: quiet" quiet
  check "($mode a) ... nothing made" nothing_made
  run wrapper_dir="$dir" CLAUDE_ENV_FILE=
  check "($mode a) CLAUDE_ENV_FILE empty: quiet" quiet
  check "($mode a) ... nothing made" nothing_made

  fresh
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  check "($mode b) missing file: quiet" quiet
  check "($mode b) ... created with exactly the line" holds "$line"
  # Resume, clear and compact.
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  check "($mode b) again: quiet" quiet
  check "($mode b) ... the line is there once" holds "$line"

  # Another hook's lines.
  fresh
  printf 'export A=1\nexport B="x  y"\\z\n' >"$file"
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  check "($mode c) other lines: quiet" quiet
  check "($mode c) ... kept in order, the line last" holds "export A=1
export B=\"x  y\"\\z
$line"
  fresh
  printf 'export A=1' >"$file"
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  check "($mode c2) a last line without a newline: quiet" quiet
  check "($mode c2) ... is kept apart from the hook's" holds "export A=1
$line"
  fresh
  printf '%s' "$line" >"$file"
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  check "($mode c3) the line without a newline: quiet" quiet
  check "($mode c3) ... the file is unchanged" [ "$(cat "$file"; printf x)" = "${line}x" ]

  fresh
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$case_dir/none/env"
  check "($mode d) no such directory: quiet" quiet
  check "($mode d) ... nothing made" nothing_made
  fresh
  mkdir "$file"
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  check "($mode d2) a directory: quiet" quiet
  if [ "$(id -u)" = 0 ]; then
    echo "skip ($mode e) unwritable and unreadable files: running as root, which ignores the mode"
  else
    fresh
    echo 'export A=1' >"$file"
    chmod 400 "$file"
    run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
    check "($mode e) read-only file: quiet" quiet
    check "($mode e) ... unchanged" holds 'export A=1'
    fresh
    : >"$file"
    chmod 000 "$file"
    run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
    check "($mode e2) unreadable file: quiet" quiet
  fi
  fresh
  mkfifo "$file"
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  check "($mode f) a FIFO: quiet, without blocking" quiet

  for bad in "" "/a b" "/a'b" '/a"b' '/a$b' '/a;b' '/a
b'; do
    fresh
    echo 'export A=1' >"$file"
    run wrapper_dir="$bad" CLAUDE_ENV_FILE="$file"
    check "($mode g) wrapper_dir '$bad': quiet" quiet
    check "($mode g) ... the file is untouched" holds 'export A=1'
  done
  fresh
  run CLAUDE_ENV_FILE="$file"
  check "($mode g2) wrapper_dir unset: quiet" quiet
  check "($mode g2) ... nothing made" nothing_made

  # A pipe nothing closes: opened for both reading and writing.
  fresh
  mkfifo "$root/pipe$mode"
  exec 9<>"$root/pipe$mode"
  stdin_file=/dev/fd/9
  run wrapper_dir="$dir" CLAUDE_ENV_FILE="$file"
  exec 9>&-
  check "($mode h) stdin never closes: quiet, without waiting" quiet
  check "($mode h) ... and the line is written" holds "$line"

  # --- the runtime base: A fresh machine; every failure is silent -----------
  # A base that isn't the module's (runtime-base.nix), so a script that spells
  # the path out fails. -O has no case: the build has one user.
  fresh
  home="$case_dir/home"
  base="$home/scratch/base/run"
  mkdir "$home"
  tools=(HOME="$home" runtime_base=scratch/base/run mkdir_bin="$mkdir_bin" chmod_bin="$chmod_bin" timeout_bin="$timeout_bin")
  hook=("${tools[@]}" wrapper_dir="$dir" CLAUDE_ENV_FILE="$file")
  run "${hook[@]}"
  check "($mode m) missing base: quiet" quiet
  check "($mode m) ... made, mode 700" [ "$(mode_of "$base")" = 700 ]
  check "($mode m) ... and the line is written" holds "$line"
  chmod 755 "$base"
  run "${hook[@]}"
  check "($mode m2) again, with mode 755 and the line there: quiet" quiet
  check "($mode m2) ... set to 700" [ "$(mode_of "$base")" = 700 ]
  rmdir "$base"
  run "${tools[@]}"
  check "($mode m3) no env file or wrapper_dir: quiet" quiet
  check "($mode m3) ... and the base is made all the same" [ "$(mode_of "$base")" = 700 ]
  rmdir "$base"
  mkdir -m 755 "$case_dir/elsewhere"
  ln -s "$case_dir/elsewhere" "$base"
  run "${hook[@]}"
  check "($mode n) base is a link: quiet" quiet
  check "($mode n) ... the target's mode is untouched" [ "$(mode_of "$case_dir/elsewhere")" = 755 ]
  rm "$base"
  ln -s "$case_dir/nowhere" "$base"
  run "${hook[@]}"
  check "($mode n2) base is a dangling link: quiet" quiet
  check "($mode n2) ... the target isn't made" [ ! -e "$case_dir/nowhere" ]
  rm "$base"
  echo kept >"$base"
  run "${hook[@]}"
  check "($mode n3) base is a file: quiet" quiet
  check "($mode n3) ... kept" [ "$(<"$base")" = kept ]
  rm "$base"
  # A stand-in mkdir or chmod that fails noisily, is missing, or hangs.
  write_exe "$case_dir/fail" 'echo noise; echo noise >&2; exit 1'
  write_exe "$case_dir/hang" 'exec "$STUB_SLEEP" 30'
  for bad in "$case_dir/fail" "$case_dir/none" "$case_dir/hang"; do
    for state in missing present; do
      [ "$state" = missing ] || mkdir -m 755 "$base"
      rm -f "$file"
      SECONDS=0
      run "${hook[@]}" mkdir_bin="$bad" chmod_bin="$bad" STUB_SLEEP="$sleep_bin"
      elapsed=$SECONDS
      check "($mode o) ${bad##*/}, base $state: quiet" quiet
      check "($mode o) ... within 4 seconds" [ "$elapsed" -le 4 ]
      check "($mode o) ... and the line is written" holds "$line"
    done
    rmdir "$base"
  done
  run "${hook[@]}" timeout_bin="$case_dir/none"
  check "($mode o2) no timeout: quiet" quiet
  for drop in HOME= runtime_base= timeout_bin=; do
    run "${hook[@]}" "$drop"
    check "($mode p) $drop: quiet" quiet
    check "($mode p) ... no base" [ ! -e "$base" ]
  done
  if [ "$(id -u)" != 0 ]; then
    rmdir "$home/scratch/base"
    chmod 555 "$home/scratch"
    run "${hook[@]}"
    check "($mode q) unwritable parent: quiet" quiet
    chmod 755 "$home/scratch"
  fi
done

# --- what the line does ----------------------------------------------------

# path_after <probe> [<PATH>]: PATH after the probe ran the file.
path_after() { env -i "$bash_bin" --norc --noprofile -euc "$1" probe "$file" "${2-}"; }
fresh
printf '%s\n' "$line" >"$file"
code=0
once='PATH=$2; . "$1"; printf "%s" "$PATH"'
twice='PATH=$2; . "$1"; . "$1"; printf "%s" "$PATH"'
no_path='unset PATH; . "$1"; printf "%s" "$PATH"'
check "(i) run twice: the directory is first, once" [ "$(path_after "$twice" /a:/b)" = "$dir:/a:/b" ]
check "(j) PATH unset: the directory alone" [ "$(path_after "$no_path")" = "$dir" ]
check "(j) PATH empty: the directory alone" [ "$(path_after "$once" "")" = "$dir" ]
check "(k) already in the middle: unchanged" [ "$(path_after "$once" "/a:$dir:/b")" = "/a:$dir:/b" ]
check "(k) a longer path that starts with it doesn't count" \
  [ "$(path_after "$once" "$dir/sub:/b")" = "$dir:$dir/sub:/b" ]

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
