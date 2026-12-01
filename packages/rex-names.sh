#!/usr/bin/env bash
# The hooks that name the Rex session after the project and the Rex tab after
# the stage of the work (#178). Built as `coldlogic-rex-names` (rex-names.nix),
# whose build runs the cases in rex-names-test.sh. devenv.nix runs it as
#
#   coldlogic-rex-names session-start|session-end|agent|skill|expansion|bash|stop
#
# with the hook's JSON on stdin. Invariants:
#   - Never another tab: targets are the full IDs `rex whoami` answers for this
#     pane's REX_BLOCK, which `rex session inspect` must list, never input.
#   - Never another command: only whoami, session inspect, session rename and
#     window rename, all through rex_run, which never starts a server.
#   - Never a name the user chose: a label is replaced only when, read in the
#     same run, it is Rex's default or exactly the one last set here.
#   - Never a shell over input, and never an option: no eval, every argument one
#     quoted word, and a label is fixed words, digits and cleaned text.
#   - Never output: a hook's stdout becomes context. And exit 0 always.
#   - Never long: every rex and git call is timed, and none starts after 8 s.
#   - Nothing private kept: state holds IDs, a pid, labels and PR numbers.
exec >/dev/null 2>&1
set +e +o pipefail
set -u
trap 'exit 0' EXIT
export LC_ALL=C

[ "${COLDLOGIC_REX_NAMES:-}" != 0 ] || exit 0
uuid='[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}'
[[ "${REX_BLOCK:-}" =~ ^block:$uuid$ ]] || exit 0
[ -n "${HOME:-}" ] || exit 0
mode="${1:-}"
case "$mode" in
  session-start | session-end | agent | skill | expansion | bash | stop) ;;
  *) exit 0 ;;
esac
SECONDS=0

# ---------------------------------------------------------------- the event --

input=""
IFS= read -r -d '' -t 2 input
if [ "$mode" = bash ]; then
  # Most commands end here, before any process is started.
  [[ "$input" == *gh-app* ]] ||
    [[ "$input" == *git* && ("$input" == *switch* || "$input" == *checkout*) ]] || exit 0
fi

# fields <jq program> [<jq args>]: sets `f` to the program's strings, from
# $json. NUL-separated, since a command has newlines in it.
f=()
fields() {
  local program="$1"
  shift
  f=()
  mapfile -d '' -t f < <(jq -j "$@" "
    def s: if type == \"string\" then split(\"\\u0000\") | join(\"\") else \"\" end;
    def get(p): [p?] | .[0] | s;
    $program | ., \"\\u0000\"" <<<"$json")
}
json="$input"
# shellcheck disable=SC2016  # $mode is jq's
fields '(
  get(.session_id), get(.cwd), get(.agent_type),
  if $mode == "agent" then get(.tool_input.subagent_type), get(.tool_input.name)
  elif $mode == "skill" then get(.tool_input.skill), get(.tool_input.args)
  elif $mode == "expansion" then get(.command_name), get(.command_args)
  elif $mode == "session-start" then get(.source)
  elif $mode == "bash" then get(.tool_input.command), get(.tool_response.stdout)
  else "", "" end)' --arg mode "$mode"
session="${f[0]:-}" cwd="${f[1]:-}" agent_type="${f[2]:-}" a="${f[3]:-}" b="${f[4]:-}"
[[ "$session" =~ ^[A-Za-z0-9-]{1,64}$ ]] || exit 0

# clean <text> <length>: sets `cleaned` to it in the small alphabet.
clean() {
  cleaned="${1//[!A-Za-z0-9._-]/-}"
  while [[ "$cleaned" == [-.]* ]]; do cleaned="${cleaned:1}"; done
  cleaned="${cleaned:0:$2}"
}

# branch_topic <branch>: sets `topic`.
branch_topic() {
  topic=""
  case "$1" in
    "" | main | master | worktree-*) return ;;
  esac
  clean "${1#*/}" 24
  topic="$cleaned"
}

run_git() {
  ((SECONDS <= 8)) || return 1
  GIT_OPTIONAL_LOCKS=0 timeout -k 1 2 git "$@" </dev/null
}

# The topic of the branch the event's directory is on.
cwd_topic() {
  topic=""
  [ -n "$cwd" ] || return
  branch_topic "$(run_git -C "$cwd" symbolic-ref --short -q HEAD)"
}

# stage_of <agent type>: sets `stage`, or fails for any other agent.
stage_of() {
  case "${1#coldlogic:}" in
    researcher) stage=Research ;;
    planner | planner-plus) stage=Planning ;;
    coder | coder-plus) stage=Coding ;;
    *) return 1 ;;
  esac
}

# number_in <text>: sets `number` to the PR number in a command's arguments.
number_in() {
  local word='(^|[[:space:]])#?([0-9]{1,6})([[:space:]]|$)' url='/pull/([0-9]{1,6})([^0-9]|$)'
  number=""
  if [[ "$1" =~ $word ]]; then
    number="${BASH_REMATCH[2]}"
  elif [[ "$1" =~ $url ]]; then
    number="${BASH_REMATCH[1]}"
  fi
}

# What the event means: the stage and topic to show, a PR to add to or drop
# from the waiting ones (`only`: the one there is), and whether they are
# forgotten first.
stage="" topic="" add="" drop="" clear=0

read_agent() {
  stage_of "$a" || exit 0
  clear=1
  if [[ "$b" =~ -([0-9]{1,6})$ ]]; then
    topic="#${BASH_REMATCH[1]}"
  else
    cwd_topic
  fi
}

read_review() {
  case "$a" in
    code-review | code-review:code-review) ;;
    *) exit 0 ;;
  esac
  stage=Reviewing
  # An option's value that may be a number, and isn't the PR's. (`=5` is never
  # read as one.)
  local args="$b" findings='(^|[[:space:]])--max-findings[[:space:]]+[^[:space:]]+'
  while [[ "$args" =~ $findings ]]; do args="${args/"${BASH_REMATCH[0]}"/}"; done
  number_in "$args"
  if [ -n "$number" ]; then topic="#$number"; else cwd_topic; fi
}

# Read from the command's text, so wrappers (`devenv shell --`, `env -C`) don't
# matter. A mention of it in an echo or a commit message counts too: a wrong
# topic until the next event.
read_bash() {
  local command="${a//$'\\\n'/ }" name line view
  local start='(^|[^A-Za-z0-9_./-])' gap='[[:blank:]]+' word='[^[:space:];&|]+'
  local quoted="('[^']*'|\"[^\"]*\"|$word)"
  # 1 start, 2-3 -C, 4 the verb, 5 its options, 6 the create option, 7 the name.
  local branch="${start}git($gap-C$gap$quoted)*$gap(switch|checkout)($gap$word)*$gap"
  branch+="(-[A-Za-z]*[cCbB]|--create|--force-create)$gap$quoted"
  local pr="${start}gh-app($gap$word)*${gap}pr$gap" view_rest=$'view([^;&|\n]*)'
  local created='^https://github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+/pull/([1-9][0-9]{0,6})$'
  local json_state='"state":[[:space:]]*"(MERGED|CLOSED)"'
  local line_state=$'(^|\n)state:[[:space:]]+(MERGED|CLOSED)'

  if [[ "$command" =~ $branch ]]; then
    name="${BASH_REMATCH[7]}"
    name="${name#[\"\']}"
    name="${name%[\"\']}"
    if [[ "$name" =~ ^[A-Za-z0-9._/-]+$ ]]; then
      stage_of "$agent_type" || stage=Coding
      branch_topic "$name"
      clear=1
    fi
  fi
  if [[ "$command" =~ $pr(create|new)([[:space:]]|$) ]]; then
    while IFS= read -r line; do
      if [[ "$line" =~ $created ]]; then add="${BASH_REMATCH[1]}"; fi
    done <<<"$b"
  fi
  if [ -n "$add" ]; then
    stage=PR topic=""
  elif [ -z "$stage" ] && [[ "$command" =~ $pr$view_rest ]]; then
    view="${BASH_REMATCH[3]}"
    # The header only: the PR's body comes after a `--` line.
    b="${b%%$'\n--\n'*}"
    [[ "$b" =~ $json_state || "$b" =~ $line_state ]] || exit 0
    number_in "$view"
    drop="${number:-only}"
  fi
  [ -n "$stage$drop" ] || exit 0
}

case "$mode" in
  agent) read_agent ;;
  skill | expansion) read_review ;;
  bash) read_bash ;;
  stop) stage=PR ;;
esac

# Only the tests set it: what the event was read as, with no Rex.
if [ -n "${COLDLOGIC_REX_NAMES_EXPLAIN:-}" ]; then
  echo "stage=$stage topic=$topic add=$add drop=$drop clear=$clear" >>"$COLDLOGIC_REX_NAMES_EXPLAIN"
  exit 0
fi

# ---------------------------------------------------------------------- Rex --

rex_run() {
  ((SECONDS <= 8)) || return 1
  command -v rex >/dev/null || return 1
  timeout -k 1 3 rex --autostart=false --timeout 2s "$@" </dev/null
}

# Sets rex_session and rex_window to what holds this pane, or ends the run.
locate() {
  json="$(rex_run whoami --json)" || exit 0
  fields '(get(.block_id), get(.session_id), get(.window_id))'
  rex_session="${f[1]:-}" rex_window="${f[2]:-}"
  [ "${f[0]:-}" = "$REX_BLOCK" ] || exit 0
  [[ "$rex_session" =~ ^session:$uuid$ && "$rex_window" =~ ^window:$uuid$ ]] || exit 0
}

# Sets session_label and window_label to the labels now, or ends the run when
# Rex doesn't list this pane in the tab.
inspect() {
  json="$(rex_run session inspect "$rex_session" --json)" || exit 0
  # shellcheck disable=SC2016  # jq's variables
  fields '(
    get(.label),
    get([.windows[] | select(.window_id == $w
      and ([.layers[]?.blocks[]?.block_id] | index($b) != null))][0].label))' \
    --arg w "$rex_window" --arg b "$REX_BLOCK"
  session_label="${f[0]:-}" window_label="${f[1]:-}"
  [ -n "$session_label" ] && [ -n "$window_label" ] || exit 0
}

# -------------------------------------------------------------------- state --

dir="${XDG_STATE_HOME:-$HOME/.local/state}/coldlogic/rex"

# One run at a time, across reading Rex, renaming and recording it: otherwise
# the label and its record could differ, and the tab would count as the user's.
lock() {
  local tries="$1" old=""
  [ -e "$dir" ] || { mkdir -p "${dir%/*}" && mkdir -m 700 "$dir"; }
  [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ] || exit 0
  while ! mkdir "$dir/lock"; do
    ((tries-- > 0)) || exit 0
    if [ -z "$old" ] && [ -n "$(find "$dir/lock" -maxdepth 0 -mmin +0.5)" ]; then
      old=removed
      rmdir "$dir/lock"
    else
      sleep 0.1
    fi
  done
  trap 'rmdir "$dir/lock"; exit 0' EXIT
}

# read_state <file>: sets owner, pid, label and, for a tab, the stage, topic and
# PRs last shown. Fails for a file that may not be used; one that is missing or
# holds anything else is no record.
read_state() {
  file="$1" owner="" pid="" label="" was_stage="" was_topic="" prs=""
  [ ! -L "$file" ] || return 1
  [ -e "$file" ] || return 0
  [ -f "$file" ] && [ -O "$file" ] || return 1
  json="$(<"$file")"
  fields 'if type == "object"
    and (del(.prs) | all(.[]; type == "string"))
    and (.prs | type == "array" and all(.[]; type == "string" and test("^[0-9]{1,7}$")))
    then get(.owner), get(.pid), get(.label), get(.stage), get(.topic), (.prs | join(" "))
    else empty end'
  owner="${f[0]:-}" pid="${f[1]:-}" label="${f[2]:-}"
  was_stage="${f[3]:-}" was_topic="${f[4]:-}" prs="${f[5]:-}"
}

# Replaces $file with what read_state set, as changed since.
write_state() {
  local tmp
  tmp="$(mktemp "$file.XXXXXX")" || return 1
  # shellcheck disable=SC2016  # jq's variables
  if jq -n --arg owner "$owner" --arg pid "$pid" --arg label "$label" \
    --arg stage "$was_stage" --arg topic "$was_topic" --arg prs "$prs" \
    '{$owner, $pid, $label, $stage, $topic} | with_entries(select(.value != ""))
      | .prs = ($prs | split(" ") | map(select(. != "")))' >"$tmp"; then
    mv -f "$tmp" "$file"
  else
    rm -f "$tmp"
  fi
}

# Takes $file for this session unless another that lives has it. The work of a
# dead owner, or of one that ended before a new session, isn't this session's:
# only the label is kept. /clear and /resume go on with it, and in the owner's
# own process they take its claim even when its SessionEnd didn't free it.
claim() {
  local me="${COLDLOGIC_REX_NAMES_PID:-$PPID}"
  [[ "$me" =~ ^[0-9]+$ ]] && ((me > 1)) || me=""
  if [ -n "$owner" ] && [ "$owner" != "$session" ]; then
    if [[ "$a" == clear || "$a" == resume ]] && [ -n "$me" ] && [ "$pid" = "$me" ]; then
      :
    elif [ -n "$pid" ] && ! kill -0 "$pid"; then
      was_stage="" was_topic="" prs=""
    else
      return 1
    fi
  elif [ -z "$owner" ] && [[ "$a" == startup || "$a" == fork ]]; then
    was_stage="" was_topic="" prs=""
  fi
  owner="$session"
  pid="$me"
  write_state
}

# -------------------------------------------------------------------- modes --

session_start() {
  local common
  locate
  lock 20
  find "$dir" -maxdepth 1 -type f \( -name 'window-*' -o -name 'session-*' \) -mtime +30 -delete
  if read_state "$dir/window-${rex_window#window:}.json"; then claim; fi

  # The main checkout's name, from a worktree too. Without one the Rex session
  # isn't claimed, or this session would keep others from naming it.
  common="$(run_git -C "${CLAUDE_PROJECT_DIR:-$cwd}" rev-parse --path-format=absolute --git-common-dir)"
  [[ "$common" == */.git ]] || exit 0
  common="${common%/.git}"
  clean "${common##*/}" 40
  [ -n "$cleaned" ] || exit 0
  read_state "$dir/session-${rex_session#session:}.json" && claim || exit 0

  inspect
  [ "$session_label" != "$cleaned" ] || exit 0
  # Rex's generated labels are two words, and count as such only until the
  # hooks first name the session.
  if [ -n "$label" ]; then
    [ "$session_label" = "$label" ] || exit 0
  else
    [[ "$session_label" =~ ^[a-z]+-[a-z]+$ ]] || exit 0
  fi
  rex_run session rename -- "$rex_session" "$cleaned" || exit 0
  label="$cleaned"
  write_state
}

# No rex and no git: Claude Code waits for this one while it exits.
session_end() {
  local each
  [ -d "$dir" ] || exit 0
  lock 10
  for each in "$dir"/window-*.json "$dir"/session-*.json; do
    if read_state "$each" && [ "$owner" = "$session" ]; then
      owner="" pid=""
      write_state
    fi
  done
}

# tab_label: sets `new` to the label for the stage, topic and PRs.
tab_label() {
  local list n
  read -r -a list <<<"$prs"
  if [ "$was_stage" != PR ]; then
    new="$was_stage${was_topic:+ $was_topic}"
  elif ((${#list[@]} == 1)); then
    new="PR #$prs waiting"
  else
    new="PRs"
    for n in "${list[@]:0:3}"; do new+=" #$n"; done
    if ((${#list[@]} > 3)); then new+=" +$((${#list[@]} - 3))"; fi
    new+=" waiting"
  fi
  new="${new:0:40}"
}

# without <number>: takes it out of the PRs.
without() {
  local kept="" n
  for n in $prs; do
    if [ "$n" != "$1" ]; then kept+="${kept:+ }$n"; fi
  done
  prs="$kept"
}

update_tab() {
  locate
  lock 20
  read_state "$dir/window-${rex_window#window:}.json" || exit 0
  [ "$owner" = "$session" ] || exit 0

  if [ "$clear" = 1 ]; then prs=""; fi
  if [ -n "$drop" ]; then
    # With one PR waiting, `only` is it; with several, none of them is the
    # whole list.
    if [ "$drop" = only ]; then drop="$prs"; fi
    without "$drop"
    if [ -z "$prs" ]; then
      write_state
      exit 0
    fi
  else
    if [ -n "$add" ]; then
      without "$add"
      prs="${prs:+$prs }$add"
      while [[ "$prs" == *" "*" "*" "*" "*" "*" "*" "*" "* ]]; do prs="${prs#* }"; done
    elif [ "$mode" = stop ] && [ -z "$prs" ]; then
      exit 0
    fi
    was_stage="$stage" was_topic="$topic"
  fi
  tab_label

  inspect
  if [ "$window_label" != "$new" ] &&
    { [ "$window_label" = "Window ${rex_window: -8}" ] || [ "$window_label" = "$label" ]; }; then
    rex_run window rename -- "$rex_window" "$new" || exit 0
    label="$new"
  fi
  write_state
}

case "$mode" in
  session-start) session_start ;;
  session-end) session_end ;;
  *) update_tab ;;
esac
exit 0
