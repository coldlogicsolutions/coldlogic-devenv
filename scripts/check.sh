#!/usr/bin/env bash
# The gate: every check a change to this repository passes before a commit and
# before a merge. Run it as
#
#   devenv shell --quiet -- scripts/check.sh
#
# or, with nix and devenv on PATH, directly (CI does). It runs every check even
# after one fails, prints a summary, and exits 1 if any check failed.
#
# Its tools (python3, nixfmt, shellcheck, openspec) come from the nixpkgs
# revision devenv.lock pins (scripts/check-tools.nix), not from PATH. The
# adoption test's tools come from the same revision through
# scripts/adopt-test.nix, and the layout test's through
# scripts/openspec-layout-test.nix.
#
# No `set -e`: a failing check must not stop the ones after it.
set -uo pipefail

root=$(git rev-parse --show-toplevel) || exit 1
cd "$root" || exit 1

# Every build below is the unconfigured one wherever the gate runs: a session
# carries these variables once they are set (devenv.nix, claude.code.env). The
# configured build sets them itself.
unset COLDLOGIC_MEMORY_URL COLDLOGIC_MEMORY_USER COLDLOGIC_DISABLE_AUTO_MEMORY

names=()
results=()

# step NAME COMMAND...: runs the command with its output on the terminal and
# records whether it passed.
step() {
  local name=$1
  shift
  echo
  echo "=== $name"
  if "$@"; then
    names+=("$name")
    results+=(pass)
  else
    echo "--- $name failed"
    names+=("$name")
    results+=(FAIL)
  fi
}

# skip NAME REASON: records a check that couldn't run as failed.
skip() {
  echo
  echo "=== $1"
  echo "--- $1 failed: $2"
  names+=("$1")
  results+=(FAIL)
}

# ------------------------------------------------------------------- tools --
tools_ok=1
echo "=== tools (scripts/check-tools.nix)"
if tools=$(nix build --impure --no-link --print-out-paths -f scripts/check-tools.nix) && [[ -d $tools/bin ]]; then
  export PATH=$tools/bin:$PATH
else
  tools_ok=0
  echo "--- the tools failed to build" >&2
fi

# with_tools NAME COMMAND...: a step that needs the tools.
with_tools() {
  if ((tools_ok)); then
    step "$@"
  else
    skip "$1" "tools unavailable"
  fi
}

# Runs a command on the tracked and untracked, non-ignored files matching a
# pathspec, skipping paths deleted from the working tree. Passes with a note
# when none match. (bash 3.2 has no mapfile, and expanding an empty array
# fails under set -u, so this reads into the array and guards its length.)
# files_check PATTERN COMMAND...
files_check() {
  local pattern=$1 file
  shift
  local files=()
  while IFS= read -r file; do
    [[ -e $file ]] && files+=("$file")
  done < <(git ls-files --cached --others --exclude-standard -- "$pattern")
  if ((${#files[@]} == 0)); then
    echo "no $pattern files"
    return 0
  fi
  "$@" "${files[@]}"
}

nix_files_formatted() {
  files_check '*.nix' nixfmt --check
}

shell_scripts_lint() {
  files_check '*.sh' shellcheck --shell=bash
}

# Runs adopt.sh in a fresh repository and checks the .nix files it creates
# (scripts/adopt-test.nix).
adopt_output_formatted() {
  nix build --impure --no-link -L -f scripts/adopt-test.nix
}

# Runs the pinned openspec's `openspec init` in the build sandbox and checks
# the layout it writes (scripts/openspec-layout-test.nix).
openspec_layout() {
  nix build --impure --no-link -L -f scripts/openspec-layout-test.nix
}

# Builds a fixture's shell on one profile, with the module's lock, as the
# cache job does. The copy of devenv.lock is gitignored.
fixture_builds() {
  local fixture=$1 profile=$2
  cp devenv.lock "$fixture" && (cd "$fixture" && devenv --profile "$profile" build shell)
}

# Runs openspec from a fixture's ci shell, which is where a project's gate
# runs `openspec validate`. From the shell's own packages ($DEVENV_PROFILE),
# not PATH: the shell inherits the gate's PATH, which has openspec whatever
# the profile holds.
fixture_ci_has_openspec() {
  local fixture=$1
  # shellcheck disable=SC2016  # expanded by the shell devenv starts
  cp devenv.lock "$fixture" && (cd "$fixture" && devenv --profile ci shell --quiet -- bash -c '"$DEVENV_PROFILE/bin/openspec" --version')
}

# one_value PREFIX TEXT: sets `value` to the rest of the one line of TEXT that
# starts with PREFIX. With none or several, says so and fails.
one_value() {
  local prefix=$1 line count=0
  value=""
  while IFS= read -r line; do
    if [[ $line == "$prefix"* ]]; then
      value=${line#"$prefix"}
      count=$((count + 1))
    fi
  done <<<"$2"
  if ((count == 0)); then
    echo "no line of the shell's output starts with $prefix"
    return 1
  fi
  if ((count > 1)); then
    echo "$count lines of the shell's output start with $prefix"
    return 1
  fi
  echo "$prefix$value"
}

# Enters a fixture's ci shell through the `devenv` wrapper, as a session would,
# with XDG_RUNTIME_DIR naming a directory devenv can't write. The 0555 mode is
# what makes an override that stopped reaching devenv fail here; it stops root
# from nothing, so as root only the values are checked. The ci profile has none
# of the developer profile's tasks (the plugin install, session linking) to run
# in a fixture.
#
# HOME is a scratch directory too, so no runtime dir is left in the real
# ~/.cache/devenv/run; the XDG directories keep Nix's and devenv's own caches
# where they are. The base is spelled out here, not taken from
# packages/runtime-base.nix, so the two can't drift together unseen.
#
# A subshell, so its EXIT trap removes the scratch directory on every path.
fixture_runtime_dir() (
  fixture=$1
  if [[ -z $wrapper ]]; then
    echo "the devenv wrapper failed to build (see \"devenv wrapper\" above)"
    exit 1
  fi
  scratch=$(mktemp -d "${TMPDIR:-/tmp}/coldlogic-runtime.XXXXXX") || exit 1
  ended=0
  trap '
    ended=$?
    [[ ! -d $scratch/base ]] || chmod 755 "$scratch/base"
    if ! rm -rf -- "$scratch"; then
      echo "could not remove $scratch"
      ended=1
    fi
    exit "$ended"
  ' EXIT
  mkdir "$scratch/base" "$scratch/home" || exit 1
  chmod 555 "$scratch/base" || exit 1
  session=(
    COLDLOGIC_DEVENV_SESSION=1
    XDG_RUNTIME_DIR="$scratch/base"
    HOME="$scratch/home"
    XDG_CACHE_HOME="${XDG_CACHE_HOME:-$HOME/.cache}"
    XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
    XDG_DATA_HOME="${XDG_DATA_HOME:-$HOME/.local/share}"
    XDG_STATE_HOME="${XDG_STATE_HOME:-$HOME/.local/state}"
  )
  code=0
  ok=0
  # shellcheck disable=SC2016  # expanded by the shell devenv starts
  out=$(cp devenv.lock "$fixture" && cd "$fixture" && env -u CLAUDECODE -u COLDLOGIC_FIXTURE_XDG_RUNTIME_DIR "${session[@]}" "$wrapper/bin/devenv" --profile ci shell --quiet -- bash -c 'printf "coldlogic-gate-%s=%s\n" xdg "${XDG_RUNTIME_DIR-unset}" runtime "${DEVENV_RUNTIME-unset}" fragment "${COLDLOGIC_FIXTURE_XDG_RUNTIME_DIR-unset}"') || code=$?
  if [[ -n $(ls -A "$scratch/base") ]]; then
    echo "devenv wrote to the caller's XDG_RUNTIME_DIR, $scratch/base"
    ok=1
  fi
  if ((code != 0)); then
    echo "entering the ci shell exited $code"
    exit 1
  fi
  if ! one_value coldlogic-gate-xdg= "$out"; then
    ok=1
  elif [[ $value != "$scratch/base" ]]; then
    echo "the command's XDG_RUNTIME_DIR isn't the caller's, $scratch/base"
    ok=1
  fi
  if ! one_value coldlogic-gate-runtime= "$out"; then
    ok=1
  elif [[ $value != "$scratch/home/.cache/devenv/run/devenv-"* ]]; then
    echo "DEVENV_RUNTIME isn't under $scratch/home/.cache/devenv/run"
    ok=1
  fi
  if ! one_value coldlogic-gate-fragment= "$out"; then
    ok=1
  elif [[ $value != "$scratch/base" ]]; then
    echo "a plain enterShell fragment's XDG_RUNTIME_DIR isn't the caller's, $scratch/base"
    ok=1
  fi
  exit "$ok"
)

# ------------------------------------------------------------------ checks --
with_tools "guard tests" python3 -I packages/claude-guard-test.py
with_tools "nixfmt" nix_files_formatted
with_tools "shellcheck" shell_scripts_lint
with_tools "openspec validate" openspec validate --all --strict
step "adopt: nixfmt" adopt_output_formatted
step "openspec layout" openspec_layout

# Builds this repository's shell, which builds every module package and so
# runs claude-guard's, gh-app's, session-relink's, prune-worktrees',
# claude-wrapper's, session-shell's, devenv-wrapper's, session-env's,
# openspec-files', rex-names', memory-recall's and memory-migrate's build-time
# tests, and evaluates the memory settings' self-check (memorySettingsCases)
# with nothing configured.
step "build: shell" devenv build shell
# The same with the shared memory store configured and auto memory off, so the
# self-check reads the configured settings too. Nothing contacts the host: the
# recall hook runs only in a session, and `.invalid` never resolves.
step "build: shell (memory store)" env COLDLOGIC_MEMORY_URL=https://memory.invalid COLDLOGIC_MEMORY_USER=example COLDLOGIC_DISABLE_AUTO_MEMORY=1 devenv build shell
# The store configured with auto memory left on: the recall hook without
# --auto-memory-off, and no autoMemoryEnabled or COLDLOGIC_DISABLE_AUTO_MEMORY
# from the module.
step "build: shell (memory store, auto memory on)" env COLDLOGIC_MEMORY_URL=https://memory.invalid COLDLOGIC_MEMORY_USER=example devenv build shell
# Auto memory off with no store: autoMemoryEnabled false and the variable in
# env, and none of the store's server, rules, variables or hook.
step "build: shell (auto memory off)" env COLDLOGIC_DISABLE_AUTO_MEMORY=1 devenv build shell

# The wrapper, once for every fixture's `runtime dir` step, which fails when
# it is empty.
echo
echo "=== devenv wrapper (scripts/devenv-wrapper-test.nix)"
if ! wrapper=$(nix build --impure --no-link --print-out-paths -f scripts/devenv-wrapper-test.nix) || [[ ! -x $wrapper/bin/devenv ]]; then
  wrapper=""
  echo "--- the devenv wrapper failed to build" >&2
fi

for fixture in tests/fixtures/*/; do
  fixture=${fixture%/}
  for profile in ci developer; do
    step "build: ${fixture##*/} ($profile)" fixture_builds "$fixture" "$profile"
  done
  step "ci openspec: ${fixture##*/}" fixture_ci_has_openspec "$fixture"
  step "runtime dir: ${fixture##*/}" fixture_runtime_dir "$fixture"
done

# ----------------------------------------------------------------- summary --
echo
echo "=== summary"
failed=0
for i in "${!names[@]}"; do
  printf '%-4s  %s\n' "${results[$i]}" "${names[$i]}"
  [[ ${results[$i]} == pass ]] || failed=1
done
if ((failed)); then
  echo "check: FAILED"
  exit 1
fi
echo "check: all passed"
