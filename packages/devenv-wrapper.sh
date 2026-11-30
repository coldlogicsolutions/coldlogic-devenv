#!/usr/bin/env bash
# `devenv`, as the developer shell puts it on PATH, ahead of the developer's
# own (packages/devenv-wrapper.nix). In a Claude Code session it starts the
# real devenv with XDG_RUNTIME_DIR set to the base, a directory under HOME that
# the sandbox can write (runtime-base.nix): devenv makes its runtime dir under
# that variable before it evaluates anything, and the sandbox can write neither
# /run/user/<uid> nor /tmp (#163). The shell puts the session's own value back
# for its commands (runtime-dir-restore.sh). Outside a session it only starts
# the real devenv. Either way it is replaced by it, with the same arguments,
# working directory and standard streams.
#
# It reads:
#   PATH                       where the real devenv is
#   HOME                       the base is $HOME/$runtime_base, which the built
#                              application sets; HOME unset or empty: nothing
#                              is moved
#   XDG_RUNTIME_DIR            the caller's value, recorded
#   COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR  an earlier wrapper's record
#   COLDLOGIC_DEVENV_WRAPPERS_RUN  the wrappers already run in this chain,
#                              colon-separated, never started again
#   the session variables, through `coldlogic-session-shell in-session`
# It sets, for the real devenv:
#   COLDLOGIC_DEVENV_WRAPPERS_RUN, with its own path added
# and in a session:
#   COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR  the caller's XDG_RUNTIME_DIR:
#                              `unset`, or `set:` and the value
#   XDG_RUNTIME_DIR            the base
#
# Exit codes: devenv's own; 127 when there is no devenv behind it on PATH.
#
# It uses only bash builtins, `mkdir` and `chmod` (`$mkdir_bin`, `$chmod_bin`)
# and `coldlogic-session-shell` (`$session_shell_bin`), store paths in the
# built application, and the developer's own `devenv`, from PATH. Invariant:
# nothing is added to PATH.
set -euo pipefail

self="${BASH_SOURCE[0]}"
if [ "${self#/}" = "$self" ]; then
  self="$PWD/$self"
fi
mkdir_bin="${mkdir_bin:-mkdir}"
chmod_bin="${chmod_bin:-chmod}"
session_shell_bin="${session_shell_bin:-coldlogic-session-shell}"
runtime_base="${runtime_base:?}"
seen="${COLDLOGIC_DEVENV_WRAPPERS_RUN:-}"

# is_wrapper <file>: 0 when <file> is this wrapper, through any link, or one
# already run in this chain. Invariant: no path starts a wrapper again. Two
# module versions' wrappers on PATH would otherwise start each other forever.
is_wrapper() {
  local w
  local -a ws=()
  if [ "$1" -ef "$self" ]; then
    return 0
  fi
  if [ -n "$seen" ]; then
    IFS=: read -ra ws <<<"$seen"
  fi
  for w in ${ws[@]+"${ws[@]}"}; do
    if [ -n "$w" ] && [ "$1" -ef "$w" ]; then
      return 0
    fi
  done
  return 1
}

# The real devenv: the first executable file on PATH that isn't a wrapper. An
# empty entry is skipped, not read as the current directory.
real=""
dirs=()
if [ -n "${PATH:-}" ]; then
  IFS=: read -ra dirs <<<"$PATH"
fi
for dir in ${dirs[@]+"${dirs[@]}"}; do
  if [ -z "$dir" ]; then
    continue
  fi
  cand="$dir/devenv"
  if [ -f "$cand" ] && [ -x "$cand" ]; then
    if ! is_wrapper "$cand"; then
      real="$cand"
      break
    fi
  fi
done
if [ -z "$real" ]; then
  echo "coldlogic: no devenv found on PATH behind this wrapper ($self). Install devenv, or add it to PATH." >&2
  exit 127
fi

# Once only, so nested calls don't grow the list.
case ":$seen:" in
  *":$self:"*) ;;
  *) seen="${seen:+$seen:}$self" ;;
esac
export COLDLOGIC_DEVENV_WRAPPERS_RUN="$seen"

# Invariant: outside a session nothing on disk is touched, and XDG_RUNTIME_DIR
# and any record pass through as they were. Only exit 0 is a session: a helper
# that crashes or is missing moves nothing.
if ! "$session_shell_bin" in-session </dev/null >/dev/null 2>&1; then
  exec "$real" "$@"
fi
if [ -z "${HOME:-}" ]; then
  exec "$real" "$@"
fi

# Invariant: the base is used only when it is the user's own real directory,
# mode 0700. Runtime dirs hold sockets (process-compose, databases), and the
# base is in a directory a session's commands can write.
base="$HOME/$runtime_base"
if [ -L "$base" ] || { [ -e "$base" ] && { [ ! -d "$base" ] || [ ! -O "$base" ]; }; }; then
  echo "coldlogic: not moving devenv's runtime dir: $base is a link, not a directory, or not yours. devenv keeps its own (#163)." >&2
  exec "$real" "$@"
fi
if [ -d "$base" ]; then
  if ! "$chmod_bin" 700 -- "$base" 2>/dev/null; then
    echo "coldlogic: not moving devenv's runtime dir: couldn't make $base private (chmod 700 failed). devenv keeps its own (#163)." >&2
    exec "$real" "$@"
  fi
elif ! "$mkdir_bin" -p -m 700 -- "$base" 2>/dev/null; then
  echo "coldlogic: not moving devenv's runtime dir: couldn't make $base (mkdir failed). devenv keeps its own (#163)." >&2
  exec "$real" "$@"
fi

# Invariant: the override is never recorded over a record that names another
# value. XDG_RUNTIME_DIR already at the base with a record is a nested call in
# a shell that didn't restore, so the record still holds the original.
record="${COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR-}"
keep=""
if [ "${XDG_RUNTIME_DIR-}" = "$base" ]; then
  case "$record" in
    unset | set:*) keep=1 ;;
  esac
fi
if [ -z "$keep" ]; then
  if [ -n "${XDG_RUNTIME_DIR+x}" ]; then
    record="set:$XDG_RUNTIME_DIR"
  else
    record="unset"
  fi
fi
export COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR="$record"

# Invariant: the override reaches only the process this becomes, never the
# caller's environment.
export XDG_RUNTIME_DIR="$base"
exec "$real" "$@"
