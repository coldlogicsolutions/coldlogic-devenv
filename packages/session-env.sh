#!/usr/bin/env bash
# The SessionStart hook that puts the `devenv` wrapper (devenv-wrapper.sh)
# first on a session's PATH, for a session not launched from the devenv shell
# (#163). Built as `coldlogic-session-env` (session-env.nix), whose build runs
# the cases in session-env-test.sh.
#
# Claude Code runs the contents of $CLAUDE_ENV_FILE as shell code before each
# Bash command. The hook appends one line to it:
#
#   case ":${PATH-}:" in *:<dir>:*) ;; *) export PATH=<dir>${PATH:+:$PATH} ;; esac
#
# where <dir> is $wrapper_dir, set by the built application.
#
# First it makes $HOME/$runtime_base, the base of a session's runtime dirs, or
# sets its mode to 0700: hooks run outside the sandbox, whose allowWrite entry
# for ~/.cache/devenv has no effect on Linux while that doesn't exist, and
# nothing else makes it on a fresh machine (#163). The built application also
# sets $runtime_base, $mkdir_bin, $chmod_bin and $timeout_bin.
#
# Invariants:
#   - It can't fail a session start: exit 0 always. So no `set -e`.
#   - It can't hold one up: no stdin, and the only external command, one mkdir
#     or chmod, gets 2 seconds, then is killed.
#   - It prints nothing: a SessionStart hook's stdout becomes context.
#   - It appends and never truncates, so other hooks' lines survive.
#   - The line may run before every command, and appear more than once.
#   - It writes only that line, built from a store path the module chose,
#     never from input, and makes only the base. A base that is a link, not a
#     directory or another user's is left as it is.

runtime_base="${runtime_base:-}"
if [ -n "${HOME:-}" ] && [ -n "$runtime_base" ] && [ -n "${timeout_bin:-}" ]; then
  base="$HOME/$runtime_base"
  if [ -L "$base" ]; then
    :
  elif [ -d "$base" ]; then
    if [ -O "$base" ]; then
      { "$timeout_bin" -k 1 2 "${chmod_bin:-chmod}" 700 -- "$base"; } </dev/null >/dev/null 2>&1 || true
    fi
  elif [ ! -e "$base" ]; then
    { "$timeout_bin" -k 1 2 "${mkdir_bin:-mkdir}" -p -m 700 -- "$base"; } </dev/null >/dev/null 2>&1 || true
  fi
fi

wrapper_dir="${wrapper_dir:-}"
env_file="${CLAUDE_ENV_FILE:-}"
if [ -z "$wrapper_dir" ] || [ -z "$env_file" ]; then
  exit 0
fi
# The path goes into the file unquoted.
case "$wrapper_dir" in
  *[!A-Za-z0-9+._/-]*) exit 0 ;;
esac

# shellcheck disable=SC2016  # expanded by the shell that runs the file
printf -v line 'case ":${PATH-}:" in *:%s:*) ;; *) export PATH=%s${PATH:+:$PATH} ;; esac' "$wrapper_dir" "$wrapper_dir"

# Opening a FIFO would block.
if [ -e "$env_file" ] && [ ! -f "$env_file" ]; then
  exit 0
fi

# After the loop, `have` is whatever follows the last newline.
have=""
if [ -f "$env_file" ]; then
  while IFS= read -r have; do
    if [ "$have" = "$line" ]; then
      exit 0
    fi
  done 2>/dev/null <"$env_file" || true
fi
if [ "$have" = "$line" ]; then
  exit 0
fi
# Ends a last line another hook left without a newline.
{ printf '%s%s\n' "${have:+$'\n'}" "$line" >>"$env_file"; } 2>/dev/null || true
exit 0
