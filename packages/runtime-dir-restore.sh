# shellcheck shell=bash
# Read into every shell's `enterShell` (devenv.nix). Puts a session's own
# XDG_RUNTIME_DIR back after the `devenv` wrapper (devenv-wrapper.sh) moved it
# for devenv alone, so a command behind `devenv shell --` finds the user bus
# and Rex's socket through it (#163). DEVENV_RUNTIME still names the dir
# devenv made.
#
# COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR is the wrapper's record: `unset`, or
# `set:` and the value. devenv.nix sets `coldlogic_runtime_base` just before
# this, to the wrapper's base relative to HOME (runtime-base.nix). Invariants:
# XDG_RUNTIME_DIR only ever becomes a value the wrapper recorded, and only
# while it still holds the override, so a stale or malformed record moves
# nothing; and no record reaches a command, whether or not it was used.
#
# It runs in the project's shell, maybe under `set -eu`: builtins only, no
# output, and no name left behind.
case "${COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR-}" in
  unset | set:*)
    if [ -n "${HOME-}" ] && [ -n "${coldlogic_runtime_base-}" ] && [ "${XDG_RUNTIME_DIR-}" = "${HOME-}/${coldlogic_runtime_base-}" ]; then
      case "$COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR" in
        unset) unset XDG_RUNTIME_DIR ;;
        *) export XDG_RUNTIME_DIR="${COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR#set:}" ;;
      esac
    fi
    ;;
esac
unset COLDLOGIC_DEVENV_SAVED_XDG_RUNTIME_DIR coldlogic_runtime_base
