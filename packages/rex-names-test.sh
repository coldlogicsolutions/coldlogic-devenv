#!/usr/bin/env bash
# Tests for rex-names.sh, run when packages/rex-names.nix builds:
#
#   bash packages/rex-names-test.sh packages/rex-names.sh
#
# Needs bash, coreutils, diffutils, findutils, git, grep, jq and sed. Never the real `rex`: the script
# runs with `env -i`, a PATH of two scratch directories (the stand-in, and links
# to the tools it uses, by name), a made-up REX_BLOCK, and scratch HOME and
# state directories, so there is no server or socket it could find.
#
# Commands in the events are single-quoted on purpose: nothing expands them.
# shellcheck disable=SC2016
set -eu

script="$(cd "$(dirname "${1:?usage: rex-names-test.sh <rex-names.sh>}")" && pwd)/$(basename "$1")"
root="$(mktemp -d)"
root="$(cd "$root" && pwd -P)"
trap 'rm -rf "$root"' EXIT

bash_bin="$(command -v bash)"
timeout_bin="$(command -v timeout)"
tools="$root/tools"
bin="$root/bin"
mkdir "$tools" "$bin"
for tool in find git jq mkdir mktemp mv rm rmdir sleep timeout; do
  ln -s "$(command -v "$tool")" "$tools/$tool"
done

write_exe() {
  printf '#!%s\n%s\n' "$bash_bin" "$2" >"$1"
  chmod +x "$1"
}

# The stand-in: logs each call, refuses any the script isn't meant to make.
write_exe "$bin/rex" '
printf -v line " %q" "$@"
echo "${line:1}" >>"$STUB_DIR/calls"
bad() { echo BAD >>"$STUB_DIR/calls"; exit 64; }
[ "${1-} ${2-} ${3-}" = "--autostart=false --timeout 2s" ] || bad
shift 3
rename() {
  [ "${STUB_MODE-}" != rename-fails ] || exit 1
  jq --arg id "$1" --arg label "$2" "$3" "$STUB_DIR/inspect.json" >"$STUB_DIR/new.$$" &&
    mv -f "$STUB_DIR/new.$$" "$STUB_DIR/inspect.json"
}
case "${STUB_MODE-}" in
  fail) exit 1 ;;
  hang) exec sleep 30 ;;
  slow) sleep 2.6 ;;
  garbage) echo "not json"; exit 0 ;;
esac
if [ "$*" = "whoami --json" ]; then
  echo "$(<"$STUB_DIR/whoami.json")"
elif [ "$#" = 4 ] && [ "$1 $2 $4" = "session inspect --json" ]; then
  echo "$(<"$STUB_DIR/inspect.json")"
  [ "${STUB_MODE-}" != pause ] || sleep 0.3
elif [ "$#" = 5 ] && [ "$1 $2 $3" = "session rename --" ]; then
  rename "$4" "$5" "if .session_id == \$id then .label = \$label else . end"
elif [ "$#" = 5 ] && [ "$1 $2 $3" = "window rename --" ]; then
  rename "$4" "$5" "(.windows[] | select(.window_id == \$id)).label = \$label"
else
  bad
fi'

block=block:00000000-0000-7000-8000-0000000000b1
block2=block:00000000-0000-7000-8000-0000000000b2
block3=block:00000000-0000-7000-8000-0000000000b3
session_uuid=00000000-0000-7000-8000-000000000001
window_uuid=00000000-0000-7000-8000-0000e1c63c2c
window2_uuid=00000000-0000-7000-8000-0000aaaaaaaa
default_tab="Window e1c63c2c"
passed=0
failed=0
n=0
code=0
flags=()

# ------------------------------------------------------------------ helpers --

# whoami <block> <window uuid>
whoami() {
  jq -n --arg b "$1" --arg w "window:$2" --arg s "session:$session_uuid" \
    '{block_id: $b, window_id: $w, session_id: $s}' >"$stub/whoami.json"
}

# fixture <session label> <tab label>
fixture() {
  whoami "$block" "$window_uuid"
  jq -n --arg s "session:$session_uuid" --arg sl "$1" --arg w "window:$window_uuid" --arg wl "$2" \
    --arg w2 "window:$window2_uuid" --arg b "$block" --arg b2 "$block2" --arg b3 "$block3" '
    {session_id: $s, label: $sl, windows: [
      {window_id: $w2, label: "Window aaaaaaaa", layers: [{blocks: [{block_id: $b3}]}], layout: {}},
      {window_id: $w, label: $wl, layers: [{}, {blocks: [{block_id: $b2}]}, {blocks: [{block_id: $b}]}],
        layout: {split: [{block_id: $b2}, {block_id: $b}]}}]}' >"$stub/inspect.json"
}

# fresh [<session label> [<tab label>]]: a new case, with no state.
fresh() {
  n=$((n + 1))
  case_dir="$root/case$n"
  stub="$case_dir/stub"
  state="$case_dir/state/coldlogic/rex"
  mkdir -p "$stub" "$case_dir/home"
  : >"$stub/calls"
  input="$case_dir/input"
  window_file="$state/window-$window_uuid.json"
  session_file="$state/session-$session_uuid.json"
  me=s-1
  who_pid=$$
  at="$root/plain"
  fixture "${1-gentle-marsh}" "${2-$default_tab}"
}

# run_env [VAR=value...] -- [mode]: the script with only those variables.
run_env() {
  local vars=()
  while [ "$1" != -- ]; do
    vars+=("$1")
    shift
  done
  shift
  code=0
  "$timeout_bin" 20 env -i PATH="$bin:$tools" STUB_DIR="$stub" XDG_STATE_HOME="$case_dir/state" \
    ${vars[@]+"${vars[@]}"} "$bash_bin" ${flags[@]+"${flags[@]}"} "$script" "$@" \
    <"$input" >"$case_dir/out" 2>"$case_dir/err" || code=$?
}

# run <mode> [VAR=value...]: the same, in Rex.
run() {
  local mode="$1"
  shift
  run_env HOME="$case_dir/home" REX_BLOCK="$block" COLDLOGIC_REX_NAMES_PID="$who_pid" "$@" -- "$mode"
}

check() {
  local name="$1"
  shift
  if "$@"; then
    passed=$((passed + 1))
  else
    failed=$((failed + 1))
    echo "FAIL ($opts) $name (exit $code; tab '$(tab)'; explained '$(explained)'; out '$(cat "$case_dir/out")'; calls: $(cat "$stub/calls"))"
  fi
}

mode_of() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
quiet() { [ "$code" = 0 ] && [ ! -s "$case_dir/out" ] && [ ! -s "$case_dir/err" ]; }
no_state() { [ ! -e "$case_dir/state" ]; }
no_calls() { [ ! -s "$stub/calls" ]; }
# own_calls: every call so far is one of the four, on this pane's own IDs.
own_calls() {
  ! grep -vE "^--autostart=false --timeout 2s (whoami --json|session inspect session:$session_uuid --json|session rename -- session:$session_uuid [^ ]+|window rename -- window:$window_uuid ([^ ]|\\\\ )+)\$" "$stub/calls" >/dev/null
}
no_renames() { ! grep -q ' rename ' "$stub/calls"; }
calls_are() { [ "$(cat "$stub/calls")" = "$1" ]; }
forget_calls() { : >"$stub/calls"; }
tab() { jq -r --arg w "window:$window_uuid" '.windows[] | select(.window_id == $w).label' "$stub/inspect.json"; }
other_tab() { jq -r --arg w "window:$window2_uuid" '.windows[] | select(.window_id == $w).label' "$stub/inspect.json"; }
ses() { jq -r .label "$stub/inspect.json"; }
field() { jq -r ".$2" "$1"; }
explained() { if [ -e "$case_dir/explain" ]; then cat "$case_dir/explain"; fi; }
user_names_tab() {
  jq --arg w "window:$window_uuid" --arg l "$1" '(.windows[] | select(.window_id == $w)).label = $l' \
    "$stub/inspect.json" >"$stub/edit"
  mv "$stub/edit" "$stub/inspect.json"
}
user_names_session() {
  jq --arg l "$1" '.label = $l' "$stub/inspect.json" >"$stub/edit"
  mv "$stub/edit" "$stub/inspect.json"
}

# The events, from session $me in directory $at. $1 of each is its first field.
event() { jq -n --arg me "$me" --arg at "$at" "{session_id: \$me, cwd: \$at} + ($1)" "${@:2}" >"$input"; }
started() { event '{}'; run session-start ${project:+CLAUDE_PROJECT_DIR="$project"}; }
ended() { event '{}'; run session-end; }
stopped() { event '{}'; run stop; }
agent_input() {
  event '{tool_input: ({subagent_type: $t, description: "Research #999", prompt: "Research #999"}
    + if $n == "" then {} else {name: $n} end)}' --arg t "$1" --arg n "${2-}"
}
skill_input() { event '{tool_input: ({skill: $k} + if $a == "" then {} else {args: $a} end)}' --arg k "$1" --arg a "${2-}"; }
typed_input() { event '{command_name: $k, command_args: $a}' --arg k "$1" --arg a "${2-}"; }
bash_input() {
  event '{tool_input: {command: $c}, tool_response: {stdout: $o, stderr: ""}}
    + if $t == "" then {} else {agent_id: "a1", agent_type: $t} end' --arg c "$1" --arg o "${2-}" --arg t "${3-}"
}
agent() { agent_input "$@"; run agent; }
skill() { skill_input "$@"; run skill; }
typed() { typed_input "$@"; run expansion; }
bash_call() { bash_input "$@"; run bash; }
pr_url() { echo "https://github.com/example-org/widget/pull/$1"; }
opened() { bash_call 'devenv shell --quiet -- gh-app pr create --title t --body-file b' "$(pr_url "$1")"; }

# reads <what> <mode> <explain line, or nothing>: the event in $input, read
# with no Rex.
reads() {
  rm -f "$case_dir/explain"
  forget_calls
  run "$2" COLDLOGIC_REX_NAMES_EXPLAIN="$case_dir/explain"
  check "$1: quiet" quiet
  check "$1: reads '$3'" [ "$(explained)" = "$3" ]
  check "$1: no rex" no_calls
}
# bash_reads <command> <line> [<stdout> [<agent type>]]
bash_reads() {
  bash_input "$1" "${3-}" "${4-}"
  reads "bash: $1" bash "$2"
}
coding() { echo "stage=Coding topic=$1 add= drop= clear=1"; }
# is_tab <what> <label>: what the last event left, with the invariants.
is_tab() {
  check "$1: quiet" quiet
  check "$1: tab is '$2'" [ "$(tab)" = "$2" ]
  check "$1: the other tab is untouched" [ "$(other_tab)" = "Window aaaaaaaa" ]
  check "$1: no other rex command or target" own_calls
}
is_ses() {
  check "$1: quiet" quiet
  check "$1: session is '$2'" [ "$(ses)" = "$2" ]
  check "$1: the tab isn't named" [ "$(tab)" = "$default_tab" ]
  check "$1: no other rex command or target" own_calls
}

# -------------------------------------------------------------- repositories --

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null HOME="$root"
repo() {
  mkdir -p "$1"
  git -C "$1" init -q -b main
  git -C "$1" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m m
}
on() {
  at="$root/branches"
  git -C "$at" symbolic-ref HEAD "refs/heads/$1"
}
mkdir "$root/plain"
repo "$root/branches"
repo "$root/work/widget"
repo "$root/work/gadget"
repo "$root/work/-rf"
repo "$root/work/a b"
repo "$root/work/---"
git -C "$root/work/widget" worktree add -q "$root/work/widget.worktrees/fix-a" -b fix/a
git -C "$root/work/widget" worktree add -q "$root/work/widget/.claude/worktrees/agent-1" -b worktree-agent-1
# A git dir that isn't a checkout's.
git init -q --bare "$root/work/bare.git"

# A pid that is certainly gone, and one that lives as long as the tests.
"$bash_bin" -c : &
dead=$!
wait "$dead"
sleep 3600 >/dev/null 2>&1 &
alive=$!
trap 'kill "$alive" 2>/dev/null; rm -rf "$root"' EXIT

# Every case holds under the options writeShellApplication sets by default too.
for opts in plain strict; do
  flags=()
  [ "$opts" = plain ] || flags=(-euo pipefail)
  project=""

  # ------------------------------------------------- whether to run at all --

  fresh
  event '{}'
  home="HOME=$case_dir/home"
  for vars in "" "REX_BLOCK=" "REX_BLOCK=block:xyz" "REX_BLOCK=window:$window_uuid" "REX_BLOCK=${block}0" "REX_BLOCK=x$block"; do
    run_env "$home" ${vars:+"$vars"} -- session-start
    check "${vars:-no REX_BLOCK}: quiet" quiet
    check "${vars:-no REX_BLOCK}: no rex" no_calls
    check "${vars:-no REX_BLOCK}: no state" no_state
  done
  run_env "$home" REX_BLOCK="$block" COLDLOGIC_REX_NAMES=0 -- session-start
  check "turned off: quiet" quiet
  check "turned off: no rex" no_calls
  run_env REX_BLOCK="$block" -- session-start
  check "no HOME: quiet" quiet
  check "no HOME: no rex" no_calls
  for mode in "" sessionstart "agent x"; do
    run "$mode"
    check "mode '$mode': quiet" quiet
    check "mode '$mode': no rex" no_calls
  done
  run_env "$home" REX_BLOCK="$block" --
  check "no mode: quiet" quiet
  check "not run: no state" no_state

  fresh
  code=0
  STUB_DIR="$stub" PATH="$bin:$tools" "$bin/rex" --autostart=false --timeout 2s kill x || code=$?
  check "the stand-in refuses another command" [ "$code" = 64 ]
  check "... and says so in the log" grep -q BAD "$stub/calls"

  # Outside Rex the input isn't waited for: a pipe nothing closes.
  fresh
  mkfifo "$case_dir/pipe"
  exec 9<>"$case_dir/pipe"
  input=/dev/fd/9
  SECONDS=0
  run_env "$home" -- bash
  check "no REX_BLOCK, stdin never closes: no wait" [ "$SECONDS" -le 1 ]
  run bash
  elapsed=$SECONDS
  exec 9>&-
  check "in Rex, stdin never closes: quiet" quiet
  check "... and ends" [ "$elapsed" -le 5 ]

  # -------------------------------------------------------- malformed input --

  for mode in session-start session-end agent skill expansion bash stop; do
    fresh
    for text in "" "not json gh-app" '["gh-app"]' '{"cwd":"gh-app"}' '{"session_id":"../gh-app"}' \
      '{"session_id":7,"x":"gh-app"}' '{"session_id":""}gh-app'; do
      printf '%s' "$text" >"$input"
      run "$mode"
      check "$mode of '$text': quiet" quiet
      check "$mode of '$text': no rex" no_calls
    done
    check "$mode, malformed: no state" no_state
  done

  # Fields of another type or missing are nothing, not an error.
  fresh
  for mode in agent skill expansion bash; do
    for text in '{}' '{tool_input: "gh-app", tool_response: 3}' '{tool_input: ["git switch"], command_name: {}}' \
      '{tool_input: {command: ["gh-app pr create"], skill: 1, subagent_type: null}}'; do
      event "$text"
      reads "$mode of $text" "$mode" ""
    done
  done

  # Most commands start no process.
  fresh
  mkdir "$case_dir/logged"
  for tool in "$tools"/*; do
    write_exe "$case_dir/logged/${tool##*/}" 'echo ran >>"$STUB_DIR/ran"'
  done
  for command in 'ls -la' 'git status' 'cargo test' 'switch x'; do
    bash_input "$command" "$(printf '%05000d' 0)"
    run bash PATH="$case_dir/logged:$bin"
    check "$command: quiet" quiet
    check "$command: nothing is run" [ ! -e "$stub/ran" ]
    check "$command: no rex" no_calls
  done
  bash_input 'git switch -c x'
  run bash PATH="$case_dir/logged:$bin"
  check "... where a switch does run something" [ -e "$stub/ran" ]

  # ------------------------------------------------------- reading: agents --

  fresh
  for prefix in "" coldlogic:; do
    for pair in researcher=Research planner=Planning planner-plus=Planning coder=Coding coder-plus=Coding; do
      agent_input "$prefix${pair%%=*}"
      reads "agent $prefix${pair%%=*}" agent "stage=${pair##*=} topic= add= drop= clear=1"
    done
  done
  for type in Explore general-purpose other:coder coldlogic:coldlogic:coder coder-plusplus Coding ""; do
    agent_input "$type" researcher-178
    reads "agent '$type'" agent ""
  done
  while IFS='|' read -r agent_name topic; do
    agent_input coldlogic:researcher "$agent_name"
    reads "agent named '$agent_name'" agent "stage=Research topic=$topic add= drop= clear=1"
  done <<'EOF'
researcher-178|#178
research-1-178|#178
r-123456|#123456
x-1234567|
researcher178|
researcher-178x|
EOF
  on feat/rex-names
  agent_input coldlogic:coder-plus coder-178
  reads "a number beats the branch" agent "$(coding '#178')"

  # Branches. None may give anything outside the alphabet.
  long="$(printf '%080d' 0)"
  while IFS='|' read -r branch topic; do
    on "$branch"
    agent_input coldlogic:coder
    reads "branch $branch" agent "$(coding "$topic")"
  done <<EOF
feat/rex-names|rex-names
fix/gh-app/x|gh-app-x
noslash|noslash
feat/v1.2_x|v1.2_x
feat/---|
feat/-.-x|x
feat/\$(reboot);--help|reboot----help
feat/$long|${long:0:24}
main|
master|
worktree-agent-ab12|
feat/main|main
EOF
  # A right-to-left override, an emoji, a C1 control: one `-` for each byte.
  while IFS='|' read -r bytes topic; do
    printf -v bytes %b "$bytes"
    on "feat/a${bytes}b"
    agent_input coldlogic:coder
    reads "a branch beyond ASCII, for $topic" agent "$(coding "$topic")"
  done <<'EOF'
\0342\0200\0256|a---b
\0360\0237\0230\0200|a----b
\0302\0233|a--b
EOF
  at="$root/branches"
  git -C "$at" update-ref --no-deref HEAD "$(git -C "$root/work/widget" rev-parse main)" 2>/dev/null ||
    git -C "$at" update-ref --no-deref HEAD "$(git -C "$at" rev-parse main)"
  git -C "$at" checkout -q --detach main
  agent_input coldlogic:coder
  reads "a detached HEAD" agent "$(coding "")"
  for at in "$root/plain" "$root/none" ""; do
    agent_input coldlogic:coder
    reads "cwd '$at'" agent "$(coding "")"
  done
  # A git that hangs is given 3 seconds.
  fresh
  mkdir "$case_dir/slow"
  write_exe "$case_dir/slow/git" 'exec sleep 30'
  on feat/x
  agent_input coldlogic:coder
  SECONDS=0
  run agent COLDLOGIC_REX_NAMES_EXPLAIN="$case_dir/explain" PATH="$case_dir/slow:$bin:$tools"
  check "git hangs: quick" [ "$SECONDS" -le 5 ]
  check "git hangs: the stage alone" [ "$(explained)" = "$(coding "")" ]

  # ------------------------------------------------------ reading: reviews --

  on feat/rex-names
  for name in code-review code-review:code-review; do
    skill_input "$name"
    reads "skill $name" skill "stage=Reviewing topic=rex-names add= drop= clear=0"
    typed_input "$name"
    reads "typed /$name" expansion "stage=Reviewing topic=rex-names add= drop= clear=0"
  done
  for name in openspec-propose security-review code-review-x x:code-review ""; do
    skill_input "$name" 182
    reads "skill '$name'" skill ""
    typed_input "$name" 182
    reads "typed '/$name'" expansion ""
  done
  while IFS='|' read -r args topic; do
    skill_input code-review "$args"
    reads "review of '$args'" skill "stage=Reviewing topic=$topic add= drop= clear=0"
    typed_input code-review "$args"
    reads "typed review of '$args'" expansion "stage=Reviewing topic=$topic add= drop= clear=0"
  done <<'EOF'
182|#182
#182|#182
high 182 --fix|#182
https://github.com/example-org/widget/pull/182|#182
https://github.com/example-org/widget/pull/182/files|#182
high --fix|rex-names
1234567|rex-names
v182|rex-names
high --max-findings 5 182|#182
high --max-findings 5|rex-names
--max-findings 5|rex-names
--max-findings all 182|#182
182 --max-findings 5|#182
--max-findings=5 182|#182
--max-findings=5|rex-names
high --max-findings #5|rex-names
high --max-findings=5 182 --fix|#182
--max-findings  5 --max-findings 6 182|#182
x--max-findings 182|#182
EOF

  # ----------------------------------------------------- reading: branches --

  at="$root/plain"
  while IFS='|' read -r command topic; do
    bash_reads "$command" "$(coding "$topic")"
  done <<'EOF'
git switch -c fix/gate|gate
devenv shell --quiet -- git switch --no-track -c feat/rex-names origin/main|rex-names
env -C /work/x git checkout -b fix/gate|gate
cd /work/x && git switch -c fix/gate|gate
git -C /work/widget.worktrees/a switch -c feat/rex-names|rex-names
git -C "/work/a b" -C c switch -c feat/x|x
git switch -fc feat/x|x
git switch -C feat/x|x
git switch --create feat/x|x
git switch --force-create feat/x|x
git checkout -B feat/x origin/main|x
git checkout -q -b feat/x|x
git switch -c 'feat/x'|x
git switch -c "feat/x"|x
bash -c 'cd y && git switch -c feat/x'|x
git switch -c main|
(git switch -c feat/x ; ls)|x
EOF
  # Text that only mentions it counts: accepted, for a label.
  bash_reads 'echo "git switch -c x"' "$(coding x)"
  bash_reads $'set -e\ngit switch -c feat/x\nls' "$(coding x)"
  bash_reads $'git switch \\\n  -c feat/x' "$(coding x)"
  bash_reads $'git switch main\ngrep -c foo bar' ""
  while IFS= read -r command; do
    bash_reads "$command" ""
  done <<'EOF'
git switch main
git switch -
git switch main && grep -c foo bar
git switch main; grep -c foo bar
git switch main | grep -c foo
git checkout -- file
mygit switch -c x
legit switch -c x
git-x switch -c x
git switch -c 'feat/$(reboot);--help'
git switch -c feat/$(reboot)
git switch -c "$BRANCH"
git switch -c
git commit -m checkout
EOF
  for pair in researcher=Research planner=Planning planner-plus=Planning coder=Coding coder-plus=Coding \
    Explore=Coding; do
    bash_reads 'git switch -c feat/x' "stage=${pair##*=} topic=x add= drop= clear=1" "" "${pair%%=*}"
  done
  bash_reads 'git switch -c feat/x' "stage=Planning topic=x add= drop= clear=1" "" coldlogic:planner

  # ------------------------------------------------ reading: pull requests --

  added() { echo "stage=PR topic= add=$1 drop= clear=0"; }
  while IFS= read -r command; do
    bash_reads "$command" "$(added 182)" "$(pr_url 182)"
    bash_reads "$command" "" "nothing"
  done <<'EOF'
gh-app pr create --fill
gh-app pr new --fill
devenv shell --quiet -- gh-app pr create --title t --body-file b
gh-app -R example-org/widget pr create --fill
cd x && gh-app pr create --fill
EOF
  for command in 'my-gh-app pr create' 'gh-app pr list' 'gh-app issue create' 'gh-app pr created' \
    'gh-app pr; create' 'gh-app; pr create'; do
    bash_reads "$command" "" "$(pr_url 182)"
  done
  create='gh-app pr create --fill'
  bash_reads "$create" "$(added 185)" "$(pr_url 182)
text
$(pr_url 185)
more"
  for text in 'see https://github.com/example-org/widget/pull/9 for details' \
    'see https://github.com/example-org/widget/pull/9' \
    'https://github.com/example-org/widget/pull/9#issuecomment-1' \
    'https://github.com/example-org/widget/pull/0' 'https://github.com/example-org/widget/pull/12345678' \
    'https://github.com/example-org/widget/issues/9' 'https://example.com/example-org/widget/pull/9' \
    'https://github.com/example-org/widget/pull/new/feat'; do
    bash_reads "$create" "" "$text"
  done
  bash_reads "git switch -c feat/x && $create" "stage=PR topic= add=182 drop= clear=1" "$(pr_url 182)"
  event '{tool_input: {command: "gh-app pr create"}}'
  reads "pr create with no response" bash ""
  event '{tool_input: {command: "gh-app pr create"}, tool_response: {stdout: ["x"]}}'
  reads "pr create with stdout not a string" bash ""

  # The two shapes gh prints: `pr view` not on a terminal, and --json state.
  dropped() { echo "stage= topic= add= drop=$1 clear=0"; }
  plain_view() { printf 'title:\tfix: a thing\nstate:\t%s\nauthor:\tcoldlogic-ai\nnumber:\t182\n--\n%s\n' "$1" "${2-}"; }
  bash_reads 'gh-app pr view 182' "$(dropped 182)" "$(plain_view MERGED)"
  bash_reads 'gh-app pr view 182' "$(dropped 182)" "$(plain_view CLOSED)"
  bash_reads 'gh-app pr view 182' "" "$(plain_view OPEN)"
  bash_reads 'gh-app pr view 182' "" "$(plain_view OPEN $'state:\tMERGED')"
  bash_reads 'gh-app pr view 182' "" 'the state: MERGED'
  bash_reads 'gh-app pr view 182 --json state' "$(dropped 182)" '{"state":"MERGED"}'
  bash_reads 'gh-app pr view 182 --json state' "$(dropped 182)" '{"state": "CLOSED"}'
  bash_reads 'gh-app pr view 182 --json state' "" '{"state":"OPEN"}'
  bash_reads 'gh-app pr view 182 --json body,state' "" '{"body":"\"state\":\"MERGED\"","state":"OPEN"}'
  merged='{"state":"MERGED"}'
  bash_reads 'gh-app pr view #182 --json state' "$(dropped 182)" "$merged"
  bash_reads "gh-app pr view $(pr_url 182) --json state" "$(dropped 182)" "$merged"
  bash_reads 'gh-app pr view --json state' "$(dropped only)" "$merged"
  bash_reads 'sleep 30 && gh-app pr view --json state | head -n 5' "$(dropped only)" "$merged"
  bash_reads 'sleep 30; devenv shell --quiet -- gh-app pr view 182 --json state; sleep 5' "$(dropped 182)" "$merged"
  bash_reads 'gh-app pr checks 182' "" "$merged"

  # ------------------------------------------------- naming the Rex session --

  ids="session:$session_uuid"
  w_id="window:$window_uuid"
  call="--autostart=false --timeout 2s"
  for project in "$root/work/widget" "$root/work/widget.worktrees/fix-a" "$root/work/widget/.claude/worktrees/agent-1"; do
    fresh
    started
    is_ses "started in $project" widget
    check "... by exactly these calls" calls_are "$call whoami --json
$call session inspect $ids --json
$call session rename -- $ids widget"
    check "... recorded" [ "$(field "$session_file" label)" = widget ]
    check "... claimed" [ "$(field "$session_file" owner) $(field "$window_file" owner)" = "s-1 s-1" ]
    check "... the state directory is private" [ "$(mode_of "$state")" = 700 ]
    check "... so are the files" [ "$(mode_of "$session_file")" = 600 ]
    check "... no lock or temporary file is left" [ "$(cd "$state" && echo *)" = "session-$session_uuid.json window-$window_uuid.json" ]
    forget_calls
    started
    check "already named: no rename" no_renames
  done
  fresh
  project="$root/work/-rf"
  started
  is_ses "a directory named -rf" rf
  fresh
  project="$root/work/a b"
  started
  is_ses "a directory with a space" a-b
  for project in "$root/plain" "$root/none" "$root/work/bare.git"; do
    fresh
    started
    is_ses "project $project" gentle-marsh
  done
  fresh
  project=""
  at="$root/work/gadget"
  started
  is_ses "no CLAUDE_PROJECT_DIR: the event's cwd" gadget
  project="$root/work/widget"
  for label in "Client work" side side-quest-2 Gentle-marsh gentle_marsh "gentle-marsh " other; do
    fresh "$label"
    started
    is_ses "session named '$label'" "$label"
    check "session named '$label': no rename" no_renames
  done
  fresh side-quest
  started
  is_ses "a generated-looking name, once" widget
  user_names_session side-quest
  started
  is_ses "... renamed back" side-quest
  user_names_session widget
  project="$root/work/gadget"
  started
  is_ses "the label last set" gadget
  project="$root/work/widget"
  fresh
  started
  user_names_session "Client work"
  started
  is_ses "renamed since" "Client work"
  fresh
  STUB_MODE_VAR=STUB_MODE=rename-fails
  event '{}'
  run session-start CLAUDE_PROJECT_DIR="$project" "$STUB_MODE_VAR"
  check "session rename fails: quiet" quiet
  check "session rename fails: not recorded" [ "$(field "$session_file" label)" = null ]

  # An old record goes, a recent one and other files stay.
  fresh
  mkdir -p "$state"
  for old in window-old session-old other; do
    echo '{}' >"$state/$old.json"
    touch -d '31 days ago' "$state/$old.json"
  done
  echo '{}' >"$state/window-new.json"
  touch -d '29 days ago' "$state/window-new.json"
  started
  check "31 days old: removed" [ ! -e "$state/window-old.json" ]
  check "31 days old, a session: removed" [ ! -e "$state/session-old.json" ]
  check "29 days old: kept" [ -e "$state/window-new.json" ]
  check "another file: kept" [ -e "$state/other.json" ]

  # ---------------------------------------------------------- naming the tab --

  fresh
  started
  forget_calls
  agent coldlogic:researcher researcher-178
  is_tab "researcher" "Research #178"
  check "researcher: exactly these calls" calls_are "$call whoami --json
$call session inspect $ids --json
$call window rename -- $w_id Research\\ #178"
  check "researcher: recorded" [ "$(field "$window_file" label)" = "Research #178" ]
  forget_calls
  agent coldlogic:researcher researcher-178
  is_tab "again" "Research #178"
  check "again: no rename" no_renames
  on feat/rex-names
  agent coldlogic:coder-plus
  is_tab "coder" "Coding rex-names"
  forget_calls
  agent Explore
  is_tab "another agent" "Coding rex-names"
  check "another agent: no rex" no_calls
  bash_call 'git switch main'
  check "a switch that creates nothing: no rex" no_calls
  skill openspec-propose
  check "another skill: no rex" no_calls
  at="$root/plain"
  agent coldlogic:planner x
  is_tab "nothing known" "Planning"
  skill code-review
  is_tab "a review, nothing known" "Reviewing"
  typed code-review 182
  is_tab "a typed review" "Reviewing #182"
  bash_call "git -C /x switch -c feat/$(printf '%080d' 0)" "" coldlogic:coder
  is_tab "a long branch" "Coding $(printf '%024d' 0)"
  bash_call 'git switch -c feat/x' "" coldlogic:planner
  is_tab "a planner's branch, an event with an agent_id" "Planning x"
  bash_call "git switch -c feat/y # window:$window2_uuid session:$session_uuid"
  is_tab "an ID in the command" "Coding y"

  # Pull requests.
  opened 182
  is_tab "one PR" "PR #182 waiting"
  opened 185
  is_tab "two PRs" "PRs #182 #185 waiting"
  opened 182
  is_tab "the same one again" "PRs #185 #182 waiting"
  skill code-review 182
  is_tab "reviewing" "Reviewing #182"
  stopped
  is_tab "the turn ends" "PRs #185 #182 waiting"
  bash_call 'gh-app pr view 185 --json state' "$merged"
  is_tab "one merged" "PR #182 waiting"
  bash_call 'gh-app pr view 999 --json state' "$merged"
  is_tab "another one merged" "PR #182 waiting"
  skill code-review 182
  bash_call 'gh-app pr view 182' "$(plain_view MERGED)"
  is_tab "the last one merged during a review" "Reviewing #182"
  stopped
  is_tab "... and the turn ends" "Reviewing #182"
  opened 186
  bash_call 'gh-app pr view' "$(plain_view MERGED)"
  is_tab "the only one, unnumbered" "PR #186 waiting"
  check "... is forgotten" [ "$(field "$window_file" 'prs | length')" = 0 ]
  forget_calls
  stopped
  check "nothing waiting: the turn's end renames nothing" no_renames
  opened 1
  opened 2
  bash_call 'gh-app pr view' "$(plain_view MERGED)"
  is_tab "unnumbered, with two waiting" "PRs #1 #2 waiting"
  opened 3
  is_tab "three PRs" "PRs #1 #2 #3 waiting"
  opened 4
  opened 5
  is_tab "five PRs" "PRs #1 #2 #3 +2 waiting"
  for number in 6 7 8 9; do opened "$number"; done
  is_tab "nine PRs, the newest eight kept" "PRs #2 #3 #4 +5 waiting"
  check "... recorded" [ "$(field "$window_file" 'prs | join(" ")')" = "2 3 4 5 6 7 8 9" ]
  bash_call 'git switch -c feat/x'
  for number in 1000001 1000002 1000003 1000004; do opened "$number"; done
  is_tab "a label over 40 characters is cut" "PRs #1000001 #1000002 #1000003 +1 waitin"
  for new in agent branch; do
    opened 300
    if [ "$new" = agent ]; then agent coldlogic:coder; else bash_call 'git switch -c feat/z'; fi
    stopped
    check "$new: forgets the PRs" [ "$(field "$window_file" 'prs | length')" = 0 ]
  done
  is_tab "... and the turn's end keeps the stage" "Coding z"
  bash_call "git switch -c feat/w && gh-app pr create --fill" "$(pr_url 400)"
  is_tab "a branch and its PR in one call" "PR #400 waiting"

  # ------------------------------------------------------ names the user chose --

  for label in "billing spike" "Window" "Window E1C63C2C" "Window aaaaaaaa" "window e1c63c2c" "Coding x" "$default_tab "; do
    fresh gentle-marsh "$label"
    started
    forget_calls
    agent coldlogic:researcher researcher-178
    is_tab "tab named '$label'" "$label"
    check "tab named '$label': no rename" no_renames
  done
  fresh
  started
  bash_call 'git switch -c feat/x'
  user_names_tab "do not touch"
  opened 182
  is_tab "renamed mid-session" "do not touch"
  check "... what happened is recorded" [ "$(field "$window_file" 'prs | join(" ")')" = 182 ]
  check "... but the label isn't" [ "$(field "$window_file" label)" = "Coding x" ]
  user_names_tab "$default_tab"
  skill code-review 182
  is_tab "the default given back" "Reviewing #182"
  user_names_tab "Coding x"
  bash_call 'git switch -c feat/y'
  is_tab "a label set earlier, not last" "Coding x"
  fresh
  started
  user_names_tab "Coding x"
  bash_call 'git switch -c feat/x'
  bash_call 'git switch -c feat/y'
  is_tab "the user's name, the same as the hooks' next" "Coding x"
  fresh
  started
  agent_input coldlogic:coder
  run agent STUB_MODE=rename-fails
  is_tab "rename fails" "$default_tab"
  check "rename fails: the record is unchanged" [ "$(field "$window_file" 'label') $(field "$window_file" stage)" = "null null" ]

  # ------------------------------------------------------------------ claims --

  fresh
  agent coldlogic:coder
  is_tab "never started" "$default_tab"
  check "never started: asks where it is, nothing else" calls_are "$call whoami --json"
  fresh
  started
  agent coldlogic:researcher researcher-178
  me=s-2
  forget_calls
  started
  check "a fork: claims nothing" [ "$(field "$window_file" owner) $(field "$session_file" owner)" = "s-1 s-1" ]
  check "a fork: renames nothing" no_renames
  forget_calls
  agent coldlogic:coder
  is_tab "a fork's agent" "Research #178"
  check "a fork's agent: asks where it is, nothing else" calls_are "$call whoami --json"
  stopped
  ended
  check "a fork's end frees nothing" [ "$(field "$window_file" owner) $(field "$session_file" owner)" = "s-1 s-1" ]
  # A second pane of the tab.
  whoami "$block2" "$window_uuid"
  me=s-3
  event '{}'
  run session-start REX_BLOCK="$block2"
  agent_input coldlogic:coder
  run agent REX_BLOCK="$block2"
  is_tab "a second pane" "Research #178"
  # Another project in another tab of the same Rex session.
  whoami "$block3" "$window2_uuid"
  event '{}'
  run session-start REX_BLOCK="$block3" CLAUDE_PROJECT_DIR="$root/work/gadget"
  agent_input coldlogic:coder
  run agent REX_BLOCK="$block3"
  check "another project: the session keeps its name" [ "$(ses)" = widget ]
  check "another project: names its own tab" [ "$(other_tab)" = Coding ]
  check "another project: and not the first" [ "$(tab)" = "Research #178" ]

  # A session with no name to give claims its tab and not the Rex session, so
  # one in another tab can name that while the first lives.
  for project in "$root/plain" "$root/none" "$root/work/bare.git" "$root/work/---"; do
    fresh
    started
    check "nameless ${project##*/}: the tab is claimed" [ "$(field "$window_file" owner)" = s-1 ]
    check "nameless ${project##*/}: the Rex session isn't" [ ! -e "$session_file" ]
    check "nameless ${project##*/}: no rename" no_renames
    agent coldlogic:coder
    is_tab "nameless ${project##*/}: names its tab" Coding
    whoami "$block3" "$window2_uuid"
    me=s-2
    event '{}'
    run session-start REX_BLOCK="$block3" CLAUDE_PROJECT_DIR="$root/work/widget"
    check "nameless ${project##*/}: another session names the Rex session" [ "$(ses)" = widget ]
    check "nameless ${project##*/}: ... and holds it" [ "$(field "$session_file" owner)" = s-2 ]
    check "nameless ${project##*/}: the first keeps its tab" [ "$(field "$window_file" owner)" = s-1 ]
  done
  project="$root/work/widget"

  # The owner's end.
  fresh
  started
  opened 182
  cp "$window_file" "$state/window-other.json"
  jq '.owner = "s-9"' "$window_file" >"$state/window-other.json"
  other_before="$(cat "$state/window-other.json")"
  forget_calls
  event '{}'
  SECONDS=0
  run session-end STUB_MODE=hang
  check "session end: quiet" quiet
  check "session end: quick" [ "$SECONDS" -le 2 ]
  check "session end: no rex" no_calls
  for file in "$window_file" "$session_file"; do
    check "session end: freed" [ "$(jq -c 'has("owner") or has("pid")' "$file")" = false ]
  done
  check "session end: the labels stay" [ "$(field "$window_file" label), $(field "$session_file" label)" = "PR #182 waiting, widget" ]
  check "session end: the PRs stay" [ "$(field "$window_file" 'prs | join(" ")')" = 182 ]
  check "session end: another's is untouched" [ "$(cat "$state/window-other.json")" = "$other_before" ]
  agent coldlogic:coder
  is_tab "after its end, nothing" "PR #182 waiting"
  me=s-2
  started
  agent coldlogic:coder
  is_tab "/clear: the new session replaces the old one's label" "Coding"
  fresh
  event '{}'
  run session-end
  check "session end with no state: quiet" quiet
  check "session end with no state: makes none" no_state

  # What the session that starts in a tab takes over, by the event's source.
  starts() {
    event '{source: $s}' --arg s "$1"
    run session-start CLAUDE_PROJECT_DIR="$project"
  }
  for source in startup fork clear resume compact "" other; do
    fresh
    started
    opened 182
    opened 185
    skill code-review 182
    ended
    me=s-2
    starts "$source"
    check "ended, then '$source': claimed" [ "$(field "$window_file" owner)" = s-2 ]
    check "ended, then '$source': the label is known" [ "$(field "$window_file" label)" = "Reviewing #182" ]
    forget_calls
    stopped
    case "$source" in
      startup | fork)
        check "ended, then '$source': no stage, topic or PRs" \
          [ "$(jq -c '[.stage, .topic, .prs]' "$window_file")" = '[null,null,[]]' ]
        is_tab "ended, then '$source', then stop" "Reviewing #182"
        check "ended, then '$source', then stop: no rename" no_renames
        agent coldlogic:coder
        is_tab "ended, then '$source': the old label can be replaced" Coding
        ;;
      *)
        is_tab "ended, then '$source', then stop" "PRs #182 #185 waiting"
        ;;
    esac
  done
  for source in startup fork; do
    fresh
    started
    opened 182
    before="$(jq -S . "$window_file")"
    starts "$source"
    check "the same owner, '$source': kept" [ "$(jq -S . "$window_file")" = "$before" ]
    skill code-review 182
    stopped
    is_tab "the same owner, '$source', then stop" "PR #182 waiting"
    before="$(cat "$window_file" "$session_file")"
    me=s-2
    forget_calls
    starts "$source"
    check "another's live claim, '$source': untouched" [ "$(cat "$window_file" "$session_file")" = "$before" ]
    check "another's live claim, '$source': no rename" no_renames
    forget_calls
    agent coldlogic:coder
    is_tab "another's live claim, '$source', its agent" "PR #182 waiting"
  done
  # The owner's SessionEnd was cut off: the next session in its process, by
  # source, then one in another process that lives.
  for pid_of in same other none; do
    for source in clear resume compact startup fork "" other; do
      fresh
      [ "$pid_of" != none ] || who_pid=x
      started
      opened 182
      skill code-review 182
      before="$(cat "$window_file" "$session_file")"
      [ "$pid_of" != other ] || who_pid="$alive"
      me=s-2
      forget_calls
      starts "$source"
      case "$pid_of $source" in
        "same clear" | "same resume")
          check "not ended, then '$source' in the $pid_of process: claimed" \
            [ "$(field "$window_file" owner) $(field "$session_file" owner) $(field "$window_file" pid)" = "s-2 s-2 $$" ]
          stopped
          is_tab "not ended, then '$source' in the $pid_of process, then stop" "PR #182 waiting"
          ;;
        *)
          check "not ended, then '$source' in the $pid_of process: untouched" [ "$(cat "$window_file" "$session_file")" = "$before" ]
          stopped
          is_tab "not ended, then '$source' in the $pid_of process, then stop" "Reviewing #182"
          ;;
      esac
    done
  done
  for source in clear resume; do
    fresh
    who_pid="$dead"
    started
    opened 182
    me=s-2
    who_pid=$$
    starts "$source"
    check "a dead owner, '$source': reset" [ "$(jq -c '[.owner, .label, .stage, .prs]' "$window_file")" = '["s-2","PR #182 waiting",null,[]]' ]
  done

  # A killed owner, and a live one.
  for who_pid in "$dead" $$ 0 1 x; do
    fresh_pid=$who_pid
    fresh
    who_pid=$fresh_pid
    started
    case "$fresh_pid" in
      0 | 1 | x) check "pid $fresh_pid: not recorded" [ "$(field "$window_file" pid)" = null ] ;;
    esac
    opened 182
    me=s-2
    who_pid=$$
    started
    if [ "$fresh_pid" = "$dead" ]; then
      check "a dead owner: replaced" [ "$(field "$window_file" owner) $(field "$session_file" owner)" = "s-2 s-2" ]
      check "a dead owner: its label is known, its PRs aren't" [ "$(jq -c '[.label, .stage, .prs]' "$window_file")" = '["PR #182 waiting",null,[]]' ]
      agent coldlogic:coder
      is_tab "a dead owner: the new one names the tab" "Coding"
    else
      check "owner with pid $fresh_pid: kept" [ "$(field "$window_file" owner) $(field "$session_file" owner)" = "s-1 s-1" ]
    fi
  done
  # Without the test's pid, the pid is the process that ran the hook.
  fresh
  event '{}'
  run_env HOME="$case_dir/home" REX_BLOCK="$block" -- session-start
  check "the recorded pid is the parent's" [ "$(field "$window_file" pid)" -gt 1 ]

  # ------------------------------------------------------------ Rex's answers --

  project="$root/work/widget"
  for answer in "$block2|$window_uuid" "|$window_uuid" "$block|../x" "$block|" "$block|${window_uuid}0"; do
    fresh
    started
    cp -R "$state" "$case_dir/before"
    whoami "${answer%%|*}" "${answer##*|}"
    for mode in session-start agent; do
      forget_calls
      agent_input coldlogic:coder
      run "$mode"
      check "$mode, whoami '$answer': quiet" quiet
      check "$mode, whoami '$answer': nothing more is asked" calls_are "$call whoami --json"
      check "$mode, whoami '$answer': state unchanged" diff -r "$state" "$case_dir/before"
    done
  done
  fresh
  started
  jq '.session_id = "session:x"' "$stub/whoami.json" >"$stub/edit"
  mv "$stub/edit" "$stub/whoami.json"
  forget_calls
  agent coldlogic:coder
  check "whoami with a bad session: nothing more is asked" calls_are "$call whoami --json"
  # Rex lists the pane elsewhere, or not at all.
  for edit in '.windows |= map(.layers = [])' '.windows |= map(.layers = [{}])' '.windows |= map(del(.layers))' \
    '.windows |= map(.layers = 3)' '.windows |= map(.layers = [{blocks: "x"}])' \
    '.windows[1].layers |= .[:2]' '.windows |= map(select(.label == "Window aaaaaaaa"))' \
    '.windows[0].layers = .windows[1].layers | .windows[0].label = .windows[1].label | .windows[1].layers = []' \
    'del(.windows)' '.windows = 3' '.windows |= map(del(.label))' 'del(.label)'; do
    fresh
    event '{}'
    jq "$edit" "$stub/inspect.json" >"$stub/edit"
    mv "$stub/edit" "$stub/inspect.json"
    started
    agent coldlogic:coder
    check "inspect after $edit: quiet" quiet
    check "inspect after $edit: no rename" no_renames
  done
  # The pane is the first block of the only layer.
  fresh
  jq --arg b "$block" '.windows[1].layers = [{blocks: [{block_id: $b}]}]' "$stub/inspect.json" >"$stub/edit"
  mv "$stub/edit" "$stub/inspect.json"
  started
  agent coldlogic:coder
  is_tab "one layer, one block" Coding

  for stub_mode in fail garbage hang; do
    for mode in session-start agent stop; do
      fresh
      agent_input coldlogic:coder
      SECONDS=0
      run "$mode" STUB_MODE="$stub_mode"
      check "$mode, rex $stub_mode: quiet" quiet
      check "$mode, rex $stub_mode: in time" [ "$SECONDS" -lt 15 ]
      check "$mode, rex $stub_mode: no rename" no_renames
      check "$mode, rex $stub_mode: no state" no_state
    done
  done
  # git is no exception: three slow runs of jq (the event, whoami, the tab's
  # claim) take the run to 9 seconds before it. With no name, the tab is
  # claimed and the Rex session isn't.
  mkdir "$root/slow-jq$opts"
  write_exe "$root/slow-jq$opts/git" 'echo ran >>"$STUB_DIR/git"'
  for slow in 0 3; do
    fresh
    event '{}'
    write_exe "$root/slow-jq$opts/jq" "sleep $slow; exec '$tools/jq' \"\$@\""
    run session-start CLAUDE_PROJECT_DIR="$project" PATH="$root/slow-jq$opts:$bin:$tools"
    check "jq takes $slow s: quiet" quiet
    if [ "$slow" = 0 ]; then
      check "jq is quick: git is run" [ -e "$stub/git" ]
    else
      check "jq is slow: claimed, but git isn't run" [ "$(field "$window_file" owner)$(ls "$stub/git" 2>/dev/null)" = s-1 ]
      check "jq is slow: the Rex session isn't claimed" [ ! -e "$session_file" ]
    fi
  done

  # Everything slow at once, but nothing slow enough to be killed: the input,
  # git and rex. No step starts after 8 seconds, so the rename isn't reached.
  fresh
  started
  forget_calls
  at="$root/branches"
  agent_input coldlogic:coder
  mkdir "$case_dir/slow"
  write_exe "$case_dir/slow/git" 'exec sleep 30'
  mkfifo "$case_dir/pipe"
  exec 9<>"$case_dir/pipe"
  cat "$input" >&9
  input=/dev/fd/9
  SECONDS=0
  run agent STUB_MODE=slow PATH="$case_dir/slow:$bin:$tools"
  exec 9>&-
  check "all slow: quiet" quiet
  check "all slow: in time" [ "$SECONDS" -lt 15 ]
  # Not the exact calls: a loaded builder could have whoami killed too.
  check "all slow: no rename" no_renames

  fresh
  agent_input coldlogic:coder
  run agent PATH="$tools"
  check "no rex on PATH: quiet" quiet
  check "no rex on PATH: no state" no_state

  # ------------------------------------------------------------------- state --

  fresh
  mkdir -p "$case_dir/elsewhere" "${state%/*}"
  ln -s "$case_dir/elsewhere" "$state"
  started
  check "the directory is a link: quiet" quiet
  check "the directory is a link: nothing in it" [ -z "$(ls -A "$case_dir/elsewhere")" ]
  check "the directory is a link: no rename" no_renames
  for which in window session; do
    fresh
    started
    agent coldlogic:coder
    if [ "$which" = window ]; then file="$window_file"; else file="$session_file"; fi
    mv "$file" "$case_dir/target"
    ln -s "$case_dir/target" "$file"
    before="$(cat "$case_dir/target")"
    user_names_session gentle-marsh
    forget_calls
    # Not even by the owner, or by a session that could claim it.
    ended
    started
    if [ "$which" = window ]; then skill code-review 1; fi
    check "a linked $which file: quiet" quiet
    check "a linked $which file: the target is unchanged" [ "$(cat "$case_dir/target")" = "$before" ]
    check "a linked $which file: still a link" [ -L "$file" ]
    if [ "$which" = window ]; then
      check "a linked window file: the tab isn't renamed" [ "$(tab)" = Coding ]
    else
      check "a linked session file: the session isn't renamed" [ "$(ses)" = gentle-marsh ]
    fi
  done
  fresh
  mkdir -p "$window_file"
  started
  check "a directory for a state file: quiet" quiet
  check "a directory for a state file: nothing is put in it" [ -z "$(ls -A "$window_file")" ]
  for text in "not json" '[]' '"x"' '' '{"owner":1,"prs":[]}' '{"owner":1,"label":"mine","prs":[]}' '{"owner":"s-1"}' '{"owner":"s-1","label":"mine","prs":["x"]}' \
    '{"owner":"s-1","label":"mine","prs":"1"}' '{"owner":"s-1","label":"mine","prs":[1]}'; do
    fresh gentle-marsh mine
    mkdir -p "$state"
    printf '%s' "$text" >"$window_file"
    printf '%s' "$text" >"$session_file"
    agent coldlogic:coder
    check "state '$text': no claim" no_renames
    started
    agent coldlogic:coder
    is_tab "state '$text': no record" mine
    check "state '$text': a default name is still replaced" [ "$(ses)" = widget ]
    user_names_tab "$default_tab"
    agent coldlogic:coder
    is_tab "state '$text': a default tab too" Coding
  done

  # The lock.
  fresh
  started
  mkdir "$state/lock"
  agent coldlogic:coder
  is_tab "the lock is held" "$default_tab"
  check "the lock is held: and left" [ -d "$state/lock" ]
  ended
  check "the lock is held: session end is quiet" quiet
  check "... and changes nothing" [ "$(field "$window_file" owner)" = s-1 ]
  touch -d '1 minute ago' "$state/lock"
  agent coldlogic:coder
  is_tab "a stale lock" Coding
  check "a stale lock: gone after" [ ! -e "$state/lock" ]
  # Three at once: whichever is last, the label and the record agree.
  forget_calls
  running=()
  for number in 1 2 3; do
    agent_input coldlogic:coder "coder-$number"
    cp "$input" "$case_dir/input$number"
    env -i STUB_MODE=pause PATH="$bin:$tools" STUB_DIR="$stub" XDG_STATE_HOME="$case_dir/state" HOME="$case_dir/home" REX_BLOCK="$block" \
      "$bash_bin" ${flags[@]+"${flags[@]}"} "$script" agent <"$case_dir/input$number" &
    running+=($!)
  done
  wait "${running[@]}"
  check "three at once: the label and the record agree" [ "$(tab)" = "$(field "$window_file" label)" ]
  # Each reads the label and renames before the next reads it.
  order="$(sed -n 's/.* inspect .*/i/p; s/.* rename .*/r/p' "$stub/calls" | tr -d '\n')"
  check "three at once: one after another ($order)" grep -qE '^(ir)+$' <<<"$order"
  check "three at once: one of theirs" grep -qE '^Coding #[123]$' <<<"$(tab)"
  agent coldlogic:coder
  is_tab "... so the next can rename it" Coding

  # What is kept, and where without XDG_STATE_HOME.
  fresh
  jq '. + {host: "host.example.invalid", account: "example@example.invalid"}' "$stub/whoami.json" >"$stub/edit"
  mv "$stub/edit" "$stub/whoami.json"
  started
  opened 182
  check "no host or account is kept" [ -z "$(grep -r example "$state" || true)" ]
  event '{}'
  run_env XDG_STATE_HOME= HOME="$case_dir/home" REX_BLOCK="$block" -- session-start
  check "no XDG_STATE_HOME: under HOME" [ "$(mode_of "$case_dir/home/.local/state/coldlogic/rex")" = 700 ]
done

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
