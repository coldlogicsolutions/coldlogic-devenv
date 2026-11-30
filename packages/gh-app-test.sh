#!/usr/bin/env bash
# Tests for gh-app.sh, run when packages/gh-app.nix builds. By hand:
#
#   devenv shell --quiet -- bash packages/gh-app-test.sh packages/gh-app.sh
#
# Needs bash 4 or later (macOS's /bin/bash is 3.2; the shell's is newer),
# coreutils and jq on PATH, and no network, key or credentials.
# Stand-ins on PATH take the place of gh-app-token (prints `stub-token`;
# fails when the case's token-fail exists) and gh. The token stand-in writes
# the XDG_CACHE_HOME it got to the case's `token-cache`, and the gh stand-in
# appends the one it got to `gh-cache`, one line per call, each `unset` when
# the variable isn't set. The gh stand-in logs each call to the case's `calls` file, one line per call, and answers from the
# case's files, running the caller's own `--jq` filter over them with jq, so
# the script's filters are what's tested:
#
#   pr view ...            pr.json, or pr-<n>.json for the n-th view of the
#                          case when it exists; fails when neither does, or
#                          when pr-<n>.fail exists
#   pr create, pr new      prints create.out when it exists; exits with the
#                          code in create-fail when that exists; copies its
#                          stdin over create-stdin when that exists
#   pr merge ...           prints merge.out when it exists; fails when
#                          merge-fail exists
#   api orgs/coldlogicsolutions/teams/developer/memberships/<login>
#                          member-<login>.json; GitHub's 404 when missing
#   api orgs/coldlogicsolutions/teams/developer
#                          team.json; GitHub's 404 when missing
#   (<slug> below is $slug, the PR's repository, as STUB_SLUG)
#   api repos/<slug>/pulls/12/reviews         reviews.json; fails when missing
#   api -X POST repos/<slug>/pulls/12/reviews {"id": 99}; fails when
#                                             approve-fail exists
#   api -X PUT .../reviews/99/dismissals      fails when dismiss-fail exists
#   api repos/<slug>/pulls/12/reviews/99      review-99.json; fails when missing
#   api repos/<slug>/rules/branches/main      rules.json; fails when missing
#   anything else          exits 0
#
# The script is run with the shell options writeShellApplication gives the
# built one (errexit, nounset, pipefail), which it has no `set` line for.
#
# The stand-ins' bodies are single-quoted on purpose: they expand when a
# stand-in runs, not when it is written.
# shellcheck disable=SC2016
set -eu

script="$(cd "$(dirname "${1:?usage: gh-app-test.sh <gh-app.sh>}")" && pwd)/$(basename "$1")"
root="$(mktemp -d)"
root="$(cd "$root" && pwd -P)"
trap 'rm -rf "$root"' EXIT

# Also run by hand inside a session or a shell, which may set these.
unset GH_APP_KEY GH_APP_APPROVER GH_TOKEN GITHUB_TOKEN GH_REPO GH_HOST XDG_CACHE_HOME

bash_bin="$(command -v bash)"
outer_path="$PATH"
passed=0
failed=0
n=0
code=0
out=""

head=1111111111111111111111111111111111111111
old=2222222222222222222222222222222222222222
moved=3333333333333333333333333333333333333333
# The team's organization's repository: the App approves only those.
slug=coldlogicsolutions/r
url="https://github.com/$slug/pull/12"

stubs="$root/stubs"
mkdir -p "$stubs"
printf '#!%s\n%s\n' "$bash_bin" '
echo "${XDG_CACHE_HOME-unset}" >"$STUB_DIR/token-cache"
: >"$STUB_DIR/token-called"
[ ! -e "$STUB_DIR/token-fail" ] || { echo "gh-app-token: stub failure" >&2; exit 1; }
[ -f "$GH_APP_KEY" ] || { echo "gh-app-token: stub got no key" >&2; exit 1; }
echo stub-token' >"$stubs/gh-app-token"
printf '#!%s\n%s\n' "$bash_bin" '
{
  printf "gh"
  printf " %s" "$@"
  printf "\n"
} >>"$STUB_DIR/calls"
echo "${GH_TOKEN-unset}" >"$STUB_DIR/token"
echo "${XDG_CACHE_HOME-unset}" >>"$STUB_DIR/gh-cache"
filter=.
method=GET
endpoint=""
args=("$@")
i=0
while ((i < ${#args[@]})); do
  case "${args[i]}" in
    --jq)
      filter="${args[i + 1]}"
      i=$((i + 2))
      ;;
    -X)
      method="${args[i + 1]}"
      i=$((i + 2))
      ;;
    -f | --json | --repo | --match-head-commit) i=$((i + 2)) ;;
    -*) i=$((i + 1)) ;;
    *)
      if ((i >= 1)) && [ "$1" = api ] && [ -z "$endpoint" ]; then endpoint="${args[i]}"; fi
      i=$((i + 1))
      ;;
  esac
done
not_found() {
  echo "{\"message\":\"Not Found\",\"status\":\"404\"}"
  echo "gh: Not Found (HTTP 404)" >&2
  exit 1
}
answer() {
  [ -f "$STUB_DIR/$1" ] || return 1
  jq -r "$filter" "$STUB_DIR/$1"
}
case "$1 ${2-}" in
  "pr view")
    count=$(($(cat "$STUB_DIR/views" 2>/dev/null || echo 0) + 1))
    echo "$count" >"$STUB_DIR/views"
    if [ -e "$STUB_DIR/pr-$count.fail" ]; then
      echo "gh: could not read the pull request" >&2
      exit 1
    elif [ -f "$STUB_DIR/pr-$count.json" ]; then
      answer "pr-$count.json"
    elif ! answer pr.json; then
      echo "gh: no pull requests found" >&2
      exit 1
    fi
    ;;
  "pr create" | "pr new")
    [ ! -e "$STUB_DIR/create-stdin" ] || cat >"$STUB_DIR/create-stdin"
    [ ! -f "$STUB_DIR/create.out" ] || cat "$STUB_DIR/create.out"
    if [ -f "$STUB_DIR/create-fail" ]; then
      echo "gh: pull request create failed" >&2
      exit "$(cat "$STUB_DIR/create-fail")"
    fi
    ;;
  "pr merge")
    [ ! -f "$STUB_DIR/merge.out" ] || cat "$STUB_DIR/merge.out"
    if [ -e "$STUB_DIR/merge-fail" ]; then
      echo "gh: auto-merge is not allowed for this repository" >&2
      exit 1
    fi
    ;;
  "api "*)
    case "$method $endpoint" in
      "GET orgs/coldlogicsolutions/teams/developer/memberships/"*)
        answer "member-${endpoint##*/}.json" || not_found
        ;;
      "GET orgs/coldlogicsolutions/teams/developer") answer team.json || not_found ;;
      "GET repos/$STUB_SLUG/pulls/12/reviews") answer reviews.json || exit 1 ;;
      "POST repos/$STUB_SLUG/pulls/12/reviews")
        [ ! -e "$STUB_DIR/approve-fail" ] || exit 1
        echo "{\"id\": 99, \"state\": \"APPROVED\"}" | jq -r "$filter"
        ;;
      "PUT repos/$STUB_SLUG/pulls/12/reviews/99/dismissals") [ ! -e "$STUB_DIR/dismiss-fail" ] || exit 1 ;;
      "GET repos/$STUB_SLUG/pulls/12/reviews/99") answer review-99.json || exit 1 ;;
      "GET repos/$STUB_SLUG/rules/branches/main") answer rules.json || exit 1 ;;
      *)
        echo "gh stand-in: unexpected api call: $method $endpoint" >&2
        exit 1
        ;;
    esac
    ;;
esac
exit 0' >"$stubs/gh"
chmod +x "$stubs/gh-app-token" "$stubs/gh"

# pr_json <state> <draft> <login> <is_bot> [<head>]: what `gh pr view --json`
# gives for the fields the script asks for.
pr_json() {
  printf '{"url":"%s","state":"%s","isDraft":%s,"headRefOid":"%s","baseRefName":"main","author":{"login":"%s","is_bot":%s}}\n' \
    "$url" "$1" "$2" "${5:-$head}" "$3" "$4"
}
# reviews_json <login>:<STATE>:<commit>...: a PR's reviews, oldest first.
reviews_json() {
  local sep="" r login state commit
  printf '['
  for r in "$@"; do
    IFS=: read -r login state commit <<<"$r"
    printf '%s{"user":{"login":"%s"},"state":"%s","commit_id":"%s"}' "$sep" "$login" "$state" "$commit"
    sep=,
  done
  printf ']\n'
}
app='coldlogic-ai[bot]'

# fresh: a case where `pr approve 12` would succeed: an open PR by derekjw,
# an active member of the team, with the App's comment review on its head.
fresh() {
  n=$((n + 1))
  case_dir="$root/case$n"
  mkdir -p "$case_dir/home"
  mkdir -p "$case_dir/tmp"
  home="$case_dir/home"
  tmp="$case_dir/tmp"
  xdg="unset"
  cwd=""
  : >"$case_dir/key.pem"
  : >"$case_dir/calls"
  pr_json OPEN false derekjw false >"$case_dir/pr.json"
  echo '{"state":"active","role":"member"}' >"$case_dir/member-derekjw.json"
  echo '{"slug":"developer"}' >"$case_dir/team.json"
  reviews_json "$app:COMMENTED:$head" >"$case_dir/reviews.json"
  key="$case_dir/key.pem"
}

# run <args...>: gh-app with the stand-ins first on PATH. Sets $code and
# $out (stdout); stderr goes to the case's `stderr`.
run() {
  code=0
  out="$(
    export STUB_DIR="$case_dir" STUB_SLUG="$slug" HOME="$home" GH_APP_KEY="$key"
    export TMPDIR="$tmp"
    # A case may put a stand-in of its own in bin.
    export PATH="$case_dir/bin:$stubs:$outer_path"
    if [ "$xdg" = unset ]; then unset XDG_CACHE_HOME; else export XDG_CACHE_HOME="$xdg"; fi
    [ -z "$cwd" ] || cd "$cwd"
    "$bash_bin" -o errexit -o nounset -o pipefail "$script" "$@" 2>"$case_dir/stderr"
  )" || code=$?
}

check() {
  name="$1"
  shift
  if "$@"; then
    passed=$((passed + 1))
    echo "ok   $name"
  else
    failed=$((failed + 1))
    echo "FAIL $name (exit $code; out '$out')"
    echo "     stderr: $(tr '\n' '|' <"$case_dir/stderr")"
    echo "     calls: $(tr '\n' '|' <"$case_dir/calls")"
  fi
}

exits() { [ "$code" = "$1" ]; }
# says <text>: stderr holds the text.
says() {
  local all
  all="$(<"$case_dir/stderr")"
  [[ $all == *"$1"* ]]
}
not_says() { ! says "$1"; }
# called <text>: some gh call's line holds the text.
called() {
  local all
  all="$(<"$case_dir/calls")"
  [[ $all == *"$1"* ]]
}
never() { ! called "$1"; }
# call_is <line>: gh was called with exactly these arguments, once or more.
call_is() {
  local l
  while IFS= read -r l; do
    if [ "$l" = "gh $1" ]; then return 0; fi
  done <"$case_dir/calls"
  return 1
}
no_calls() { [ ! -s "$case_dir/calls" ]; }
# refused <text>: exit 1, the text on stderr, nothing on stdout, and no
# approval, dismissal or merge sent.
refused() {
  exits 1 && says "$1" && [ -z "$out" ] && never "-X POST" && never "-X PUT" && never "pr merge"
}
approve_call="api -X POST repos/$slug/pulls/12/reviews -f event=APPROVE -f commit_id=$head --jq .id"

# ---------------------------------------------------------------- approve --
# (a) the approval, pinned to the head commit the checks read.
fresh
run pr approve 12
check "(a) approve: exit 0" exits 0
check "(a) ... one approval, pinned to the head" call_is "$approve_call"
check "(a) ... says so on stdout" [ "$out" = "gh-app: approved $url at its head commit ${head:0:7}" ]
check "(a) ... nothing on stderr" [ ! -s "$case_dir/stderr" ]
check "(a) ... no dismissal" never "-X PUT"
check "(a) ... the author's membership was read" called "api orgs/coldlogicsolutions/teams/developer/memberships/derekjw"
check "(a) ... as the App" [ "$(<"$case_dir/token")" = stub-token ]
check "(a) ... and nothing reached gh pr approve" never "gh pr approve"

# (a2) the repository, in each spelling and position.
for spelling in "12 -R $slug" "-R $slug 12" "12 --repo $slug" "--repo=$slug 12" "12 -R$slug" "-R$slug 12" "12 -R=$slug"; do
  fresh
  # shellcheck disable=SC2086 # the spelling's words are separate arguments
  run pr approve $spelling
  check "(a2) $spelling: exit 0" exits 0
  check "(a2) $spelling: the PR is read from that repository" called "gh pr view 12 --repo $slug --json"
  check "(a2) $spelling: approved" call_is "$approve_call"
done

# (b) arguments: a number and -R only. Nothing reaches gh.
for bad in "" "abc" "0" "012" "12 13" "$url" "12 --body x" "12 -b x" "12 --approve" "12 --admin" "12 -R" "12 -R=" "--repo" "12 --comment"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr approve $bad
  check "(b) pr approve $bad: refused" exits 1
  check "(b) pr approve $bad: says why" says "gh-app: "
  check "(b) pr approve $bad: gh never ran" no_calls
done

# (b2) help, anywhere among the arguments: usage on stdout, exit 0, no gh,
# no token, and no key needed.
for spelling in "--help" "-h" "12 --help" "-R $slug -h" "abc --help" "12 --body x -h"; do
  fresh
  key="$case_dir/missing.pem"
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr approve $spelling
  check "(b2) pr approve $spelling: exit 0" exits 0
  check "(b2) ... usage on stdout" [ "${out%%$'\n'*}" = "usage: gh-app pr approve <number> [-R owner/repo]" ]
  check "(b2) ... nothing on stderr" [ ! -s "$case_dir/stderr" ]
  check "(b2) ... gh never ran" no_calls
  check "(b2) ... no token asked for" [ ! -e "$case_dir/token-called" ]
done

# (b) the value of -R is a repository, never help: `-R -h` is refused, not
# answered with usage.
for bad in "12 -R -h" "12 -R --help" "-R -h 12" "12 --repo -h" "12 --repo=-h" "12 -R-h" "12 -R=-h" "12 --repo="; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr approve $bad
  check "(b) pr approve $bad: refused" refused "-R needs a repository"
  check "(b) pr approve $bad: no usage" not_says "usage:"
  check "(b) pr approve $bad: gh never ran" no_calls
done

# (c) the PR's state.
for state in CLOSED MERGED; do
  fresh
  pr_json "$state" false derekjw false >"$case_dir/pr.json"
  run pr approve 12
  check "(c) $state: refused" refused "is ${state,,}, not open"
done
fresh
pr_json OPEN true derekjw false >"$case_dir/pr.json"
run pr approve 12
check "(c) draft: refused" refused "is a draft"
fresh
rm "$case_dir/pr.json"
run pr approve 12
check "(c) no such PR: refused with gh's message" refused "no pull requests found"

# (d) the author.
fresh
pr_json OPEN false app/coldlogic-ai true >"$case_dir/pr.json"
run pr approve 12
check "(d) the App's own PR: refused" refused "opened by the App"
check "(d) ... before any team read" never "api orgs/"
fresh
pr_json OPEN false app/dependabot true >"$case_dir/pr.json"
run pr approve 12
check "(d) another bot: refused" refused "app/dependabot, a bot"
check "(d) ... before any team read" never "api orgs/"
fresh
pr_json OPEN false derekjw null >"$case_dir/pr.json"
run pr approve 12
check "(d) is_bot missing: refused as a bot" refused "a bot"
fresh
pr_json OPEN false "" false >"$case_dir/pr.json"
run pr approve 12
check "(d) no author login: refused" refused "can't read $url's author"
fresh
pr_json OPEN false "x/../../y" false >"$case_dir/pr.json"
run pr approve 12
check "(d) a login that isn't one: refused" refused "can't read $url's author"
check "(d) ... and never put in an API path" never "api orgs/"

# (e) team membership, read when the command runs. Fails closed.
fresh
pr_json OPEN false stranger false >"$case_dir/pr.json"
run pr approve 12
check "(e) not on the team: refused" refused "stranger isn't a member of the coldlogicsolutions/developer team"
fresh
echo '{"state":"pending","role":"member"}' >"$case_dir/member-derekjw.json"
run pr approve 12
check "(e) invited, not yet a member: refused" refused "is 'pending', not active"
fresh
rm "$case_dir/member-derekjw.json" "$case_dir/team.json"
run pr approve 12
check "(e) the App can't read the team: refused, naming the permission" refused "the App needs the organization permission Members: read"
check "(e) ... and the team" says "can't read the coldlogicsolutions/developer team"
fresh
echo '{}' >"$case_dir/member-derekjw.json"
run pr approve 12
check "(e) an answer with no state: refused" refused "not active"

# (f) the App's own review on the head commit.
fresh
reviews_json >"$case_dir/reviews.json"
run pr approve 12
check "(f) no review: refused" refused "hasn't reviewed $url at its head commit ${head:0:7}"
fresh
reviews_json "$app:COMMENTED:$old" "$app:APPROVED:$old" >"$case_dir/reviews.json"
run pr approve 12
check "(f) reviewed and approved an earlier commit only: refused" refused "hasn't reviewed"
fresh
reviews_json "derekjw:COMMENTED:$head" "derekjw:APPROVED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) someone else's review on the head: refused" refused "hasn't reviewed"
fresh
reviews_json "$app:PENDING:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) a review not yet submitted: refused" refused "hasn't reviewed"
fresh
reviews_json "$app:CHANGES_REQUESTED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) the App requested changes: refused" refused "requested changes"
fresh
reviews_json "$app:CHANGES_REQUESTED:$head" "$app:COMMENTED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) ... and a comment after it (a thread reply) doesn't take it back" refused "requested changes"
fresh
reviews_json "$app:DISMISSED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) only a dismissed review on the head: refused as unreviewed" refused "hasn't reviewed $url at its head commit ${head:0:7}; review it first"
fresh
reviews_json "$app:CHANGES_REQUESTED:$head" "$app:DISMISSED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) a change request, then some other review dismissed: the change request stands" refused "requested changes"
fresh
rm "$case_dir/reviews.json"
run pr approve 12
check "(f) the reviews can't be read: refused" exits 1
check "(f) ... with no approval" never "-X POST"
# What passes.
fresh
reviews_json "$app:CHANGES_REQUESTED:$old" "derekjw:CHANGES_REQUESTED:$head" "$app:COMMENTED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) changes requested on an earlier commit, a comment review on the head: approved" call_is "$approve_call"
fresh
reviews_json "$app:DISMISSED:$head" "$app:COMMENTED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) a dismissed review, then a comment review: approved" call_is "$approve_call"
# A deleted account's review has a null user, and one may lack its commit.
fresh
printf '[{"user":null,"state":"CHANGES_REQUESTED","commit_id":"%s"},{"user":{"login":"%s"},"state":"CHANGES_REQUESTED","commit_id":null},{"user":{"login":"%s"},"state":"COMMENTED","commit_id":"%s"}]\n' \
  "$head" "$app" "$app" "$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) a review with a null user, one with no commit: exit 0" exits 0
check "(f) ... approved" call_is "$approve_call"
fresh
printf '[{"user":null,"state":"COMMENTED","commit_id":"%s"}]\n' "$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) only a null user's review: refused" refused "hasn't reviewed"
# A dismissed review no longer stands, whatever it was: GitHub lists a
# dismissed change request, or approval, as DISMISSED.
fresh
reviews_json "$app:COMMENTED:$head" "$app:DISMISSED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) a comment, then a dismissed change request: exit 0" exits 0
check "(f) ... approved" call_is "$approve_call"
fresh
# What a withdrawn approval leaves: the comment review and a dismissed approval.
reviews_json "$app:COMMENTED:$head" "$app:DISMISSED:$head" "$app:DISMISSED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) a comment, then a withdrawn approval: approves again" call_is "$approve_call"
fresh
reviews_json "$app:COMMENTED:$head" "$app:DISMISSED:$head" "$app:CHANGES_REQUESTED:$head" >"$case_dir/reviews.json"
run pr approve 12
check "(f) a dismissed review, then a change request that stands: refused" refused "requested changes"

# (g) already approved at the head: success, and no second approval.
for later in "" "$app:COMMENTED:$head"; do
  fresh
  # Empty means no further review; quoted, as `[bot]` is a glob.
  reviews_json "$app:COMMENTED:$head" "$app:APPROVED:$head" ${later:+"$later"} >"$case_dir/reviews.json"
  run pr approve 12
  check "(g) already approved${later:+, then a comment}: exit 0" exits 0
  check "(g) ... says so" [ "$out" = "gh-app: $url is already approved by the App at its head commit ${head:0:7}" ]
  check "(g) ... and sends nothing" never "-X POST"
done

# (h) GitHub refuses the approval.
fresh
: >"$case_dir/approve-fail"
run pr approve 12
check "(h) approval fails: exit 1" exits 1
check "(h) ... says so" says "GitHub didn't take the approval"
check "(h) ... nothing on stdout" [ -z "$out" ]

# (i) the head moves between the checks and the approval: withdrawn.
fresh
pr_json OPEN false derekjw false "$moved" >"$case_dir/pr-2.json"
run pr approve 12
check "(i) head moved: exit 1" exits 1
check "(i) ... the approval was for the commit checked" call_is "$approve_call"
check "(i) ... and was dismissed" called "api -X PUT repos/$slug/pulls/12/reviews/99/dismissals"
check "(i) ... says so, and that the new head needs a review" says "the approval was withdrawn; review the new head, then approve again"
check "(i) ... nothing on stdout" [ -z "$out" ]
fresh
pr_json OPEN false derekjw false "$moved" >"$case_dir/pr-2.json"
: >"$case_dir/dismiss-fail"
run pr approve 12
check "(i) head moved, dismissal fails: exit 1" exits 1
check "(i) ... read the review to tell" called "api repos/$slug/pulls/12/reviews/99"
check "(i) ... says to dismiss by hand" says "could NOT be withdrawn"
# The dismissal fails because the ruleset already dismissed the stale
# approval on the push: withdrawn all the same.
fresh
pr_json OPEN false derekjw false "$moved" >"$case_dir/pr-2.json"
: >"$case_dir/dismiss-fail"
echo '{"id":99,"state":"DISMISSED"}' >"$case_dir/review-99.json"
run pr approve 12
check "(i) head moved, already dismissed by the ruleset: exit 1" exits 1
check "(i) ... says it was withdrawn, and that the new head needs a review" says "the approval was withdrawn; review the new head, then approve again"
check "(i) ... doesn't say to dismiss by hand" not_says "could NOT be withdrawn"
# The dismissal fails and the approval still stands: by hand.
fresh
pr_json OPEN false derekjw false "$moved" >"$case_dir/pr-2.json"
: >"$case_dir/dismiss-fail"
echo '{"id":99,"state":"APPROVED"}' >"$case_dir/review-99.json"
run pr approve 12
check "(i) head moved, dismissal fails, approval stands: exit 1" exits 1
check "(i) ... says to dismiss by hand" says "could NOT be withdrawn"
check "(i) ... doesn't say it was withdrawn" not_says "the approval was withdrawn"
# Closed, made a draft, or unreadable between the checks and the approval.
# The comment review still counts at the same head, so approving again works
# as soon as the PR passes again.
for change in closed draft unreadable; do
  fresh
  case "$change" in
    closed) pr_json CLOSED false derekjw false >"$case_dir/pr-2.json"; again="approve again once it's open" ;;
    draft) pr_json OPEN true derekjw false >"$case_dir/pr-2.json"; again="approve again once it's ready for review" ;;
    unreadable) : >"$case_dir/pr-2.fail"; again="approve again" ;;
  esac
  run pr approve 12
  check "(i) $change while approving: exit 1" exits 1
  check "(i) ... the approval was dismissed" called "api -X PUT repos/$slug/pulls/12/reviews/99/dismissals"
  check "(i) ... says so, and what to do" says "the approval was withdrawn; $again"
  check "(i) ... nothing on stdout" [ -z "$out" ]
done
fresh
pr_json OPEN false derekjw false >"$case_dir/pr-2.json"
run pr approve 12
check "(i) unchanged at the second read: approved, no dismissal" never "-X PUT"
check "(i) ... and the PR was read twice" [ "$(<"$case_dir/views")" = 2 ]

# (j) what gh pr view gives isn't the shape expected: nothing is sent.
fresh
pr_json OPEN false derekjw false "not-a-commit" >"$case_dir/pr.json"
run pr approve 12
check "(j) a head that isn't a commit id: refused" refused "can't read $url's head commit"
fresh
echo '{"url":"https://example.com/o/r/pull/12","state":"OPEN","isDraft":false,"headRefOid":"'"$head"'","author":{"login":"derekjw","is_bot":false}}' >"$case_dir/pr.json"
run pr approve 12
check "(j) a URL that isn't a GitHub PR: refused" refused "unexpected URL"

# (o) only the team's organization's PRs: elsewhere the team check means
# nothing. Owner names ignore case.
fresh
url_kept="$url"
url=https://github.com/o/r/pull/12
pr_json OPEN false derekjw false >"$case_dir/pr.json"
run pr approve 12
check "(o) a PR in another owner's repository: refused" refused "is in o's repository, not coldlogicsolutions's"
check "(o) ... before any team or review read" never "api "
fresh
url=https://github.com/coldlogicsolutions-x/r/pull/12
pr_json OPEN false derekjw false >"$case_dir/pr.json"
run pr approve 12
check "(o) an owner that only starts with the org's name: refused" refused "not coldlogicsolutions's"
fresh
slug_kept="$slug"
slug=ColdLogicSolutions/r
url="https://github.com/$slug/pull/12"
pr_json OPEN false derekjw false >"$case_dir/pr.json"
run pr approve 12
check "(o) the org's name in another case: approved" exits 0
check "(o) ... in that repository" called "api -X POST repos/ColdLogicSolutions/r/pulls/12/reviews -f event=APPROVE"
slug="$slug_kept"
url="$url_kept"

# (k) pr review --approve never reaches gh; other reviews pass through.
for spelling in "--approve" "-a" "-ab LGTM" "--approve=true" "--approve --body x" "-R o/r --approve"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr review 12 $spelling
  check "(k) pr review 12 $spelling: refused" refused "approve with gh-app pr approve"
  check "(k) pr review 12 $spelling: gh never ran" no_calls
done
fresh
run pr review 12 --comment --body "Looks right; -a isn't used."
check "(k) a comment review: exit 0" exits 0
check "(k) ... passed to gh as given" call_is "pr review 12 --comment --body Looks right; -a isn't used."
fresh
run pr review 12 --request-changes --body-file /tmp/x.md
check "(k) a change request: passed to gh as given" call_is "pr review 12 --request-changes --body-file /tmp/x.md"
# Read as gh's flag parser reads them: an approval in a cluster or with `=`,
# with a value after it, or after an option given its value with `=`.
for spelling in "-a=true" "-cab x" "--body=x -a" "--body-file=x --approve" "-b=x -ca"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr review 12 $spelling
  check "(k) pr review 12 $spelling: refused" refused "approve with gh-app pr approve"
  check "(k) pr review 12 $spelling: gh never ran" no_calls
done
fresh
run pr review 12 -ab"looks good"
check "(k) -ab\"looks good\" (a value with a space): refused" refused "refusing pr review -ablooks good"
# A body or file name that looks like an option is a value, not an approval,
# and so is anything after `--`.
for body in "-all good" "--approve-ish" "-a"; do
  for opt in --body -b; do
    fresh
    run pr review 12 --comment "$opt" "$body"
    check "(k) pr review 12 --comment $opt '$body': passed to gh" call_is "pr review 12 --comment $opt $body"
  done
done
for spelling in "-ba" "-b=-a" "--body=-a" "-F -a" "-Fa" "-R -a --body x" "--repo -a --body x" "--body x -- --approve"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr review 12 --comment $spelling
  check "(k) pr review 12 --comment $spelling: passed to gh" call_is "pr review 12 --comment $spelling"
done
# With no mode gh asks which review to give, offering Approve: refused.
for spelling in "" "--body x" "-b x" "-c=false --body x" "--comment=false --body x" "-r=false -b x" "-b -c" "--body --comment" "--body x -- --comment" "--body -h" "-b --help" "-- --help" "--help=true" "--comment=0 --body x" "--comment=f --body x" "--comment=yes --body x" "--request-changes=False -b x" "-c=0 -b x" "-r=no -b x" "-c= -b x" "--comment --comment=false -b x" "-c -c=false -b x" "--request-changes --request-changes=0 -b x" "-rc -c=f -r=false -b x"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr review 12 $spelling
  check "(k) pr review 12 $spelling (no mode): refused" refused "pr review needs --comment or --request-changes"
  check "(k) pr review 12 $spelling: gh never ran" no_calls
done
for spelling in "-c -b x" "-cb x" "-r -b x" "-rbx" "--comment=true --body x" "-c=true -b x" "--request-changes=true -F f" "-b x --comment" "--comment=1 --body x" "--comment=t --body x" "--comment=T --body x" "--comment=TRUE --body x" "--request-changes=True -b x" "-c=1 -b x" "-r=t -b x" "-c=TRUE -b x" "-c=True -b x" "--comment=false --comment -b x" "-c=false -r -b x" "--comment --comment=false --request-changes -b x" "-cr=false -b x"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr review 12 $spelling
  check "(k) pr review 12 $spelling (a mode): passed to gh" call_is "pr review 12 $spelling"
done
# Help, anywhere it isn't a value, only prints help: passed to plain gh,
# with no key needed and no token asked for.
for spelling in "--help" "-h" "12 --help" "12 -h" "12 --body x --help" "-R o/r 12 -h"; do
  fresh
  key="$case_dir/missing.pem"
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr review $spelling
  check "(k) pr review $spelling (help): exit 0" exits 0
  check "(k) pr review $spelling (help): passed to gh" call_is "pr review $spelling"
  check "(k) pr review $spelling (help): no key error" not_says "private key not found"
  check "(k) pr review $spelling (help): no token asked for" [ ! -e "$case_dir/token-called" ]
  check "(k) pr review $spelling (help): gh got no App token" [ "$(<"$case_dir/token")" = unset ]
done
for spelling in "12 --help --approve" "12 -h -a"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr review $spelling
  check "(k) pr review $spelling: still refused as an approval" refused "approve with gh-app pr approve"
done

# ------------------------------------------------------------------ merge --
# merge_case: the App's own open PR, approved by derekjw at its head.
merge_case() {
  fresh
  pr_json OPEN false app/coldlogic-ai true >"$case_dir/pr.json"
  reviews_json "derekjw:COMMENTED:$head" "derekjw:APPROVED:$head" "$app:COMMENTED:$head" >"$case_dir/reviews.json"
  echo '[{"type":"pull_request","parameters":{"required_approving_review_count":1,"dismiss_stale_reviews_on_push":true}}]' >"$case_dir/rules.json"
}
merge_case
run pr merge 12 --squash
check "(m) merge of the App's approved PR: exit 0" exits 0
check "(m) ... pinned to the head" call_is "pr merge 12 --squash --match-head-commit $head"
merge_case
pr_json OPEN false derekjw false >"$case_dir/pr.json"
run pr merge 12 --squash
check "(m) someone else's PR: refused" refused "was opened by derekjw, not the App"
merge_case
pr_json OPEN true app/coldlogic-ai true >"$case_dir/pr.json"
run pr merge 12 --squash
check "(m) draft: refused" refused "is a draft"
merge_case
run pr merge 12 --squash --admin
check "(m) --admin: refused" refused "refusing --admin"
check "(m) ... before gh runs" no_calls
merge_case
reviews_json "derekjw:APPROVED:$old" "$app:APPROVED:$head" >"$case_dir/reviews.json"
run pr merge 12 --squash
check "(m) approved before the last push, and the App's approval doesn't count: refused" refused "derekjw hasn't approved"
merge_case
reviews_json "derekjw:APPROVED:$head" "derekjw:CHANGES_REQUESTED:$head" >"$case_dir/reviews.json"
run pr merge 12 --squash
check "(m) changes requested after the approval: refused" refused "derekjw hasn't approved"
merge_case
run pr merge 12 --squash --match-head-commit "$old"
check "(m) --match-head-commit naming another commit: refused" refused "isn't $url's head"
merge_case
run pr merge 12 --squash --match-head-commit "$head"
check "(m) --match-head-commit naming the head: passed as given" call_is "pr merge 12 --squash --match-head-commit $head"
# --auto: the ruleset instead of the approval.
merge_case
reviews_json >"$case_dir/reviews.json"
run pr merge --auto --squash 12
check "(m) --auto with the approval rule: exit 0" exits 0
check "(m) ... pinned to the head" call_is "pr merge --auto --squash 12 --match-head-commit $head"
check "(m) ... the rules were read" called "api repos/$slug/rules/branches/main"
merge_case
echo '[{"type":"pull_request","parameters":{"required_approving_review_count":1,"dismiss_stale_reviews_on_push":false}}]' >"$case_dir/rules.json"
run pr merge --auto --squash 12
check "(m) --auto, approvals not dismissed on push: refused" refused "turn on auto-merge by hand"
merge_case
rm "$case_dir/rules.json"
run pr merge --auto --squash 12
check "(m) --auto, rules unreadable: refused" exits 1
check "(m) ... nothing merged" never "pr merge"
merge_case
pr_json OPEN false derekjw false >"$case_dir/pr.json"
run pr merge --auto --squash 12
check "(m) --auto on someone else's PR: refused" refused "not the App"
merge_case
run pr merge --disable-auto 12
check "(m) --disable-auto: passed straight through" call_is "pr merge --disable-auto 12"
check "(m) ... with no PR read" never "pr view"

# ----------------------------------------------------------------- create --
# create_case: gh opens PR 12 as the App and prints its URL; the base
# branch's rules require an approval that a push dismisses.
create_case() {
  fresh
  echo "$url" >"$case_dir/create.out"
  pr_json OPEN false app/coldlogic-ai true >"$case_dir/pr.json"
  echo '[{"type":"pull_request","parameters":{"required_approving_review_count":1,"dismiss_stale_reviews_on_push":true}}]' >"$case_dir/rules.json"
}
# What turns auto-merge on for the PR gh printed, and what a session is told
# to run when that fails.
auto_call="pr merge 12 --repo $slug --auto --squash --match-head-commit $head"
retry="run: gh-app pr merge 12 -R $slug --auto --squash"
# first_call_is <line>: gh's first call had exactly these arguments.
first_call_is() {
  local l
  IFS= read -r l <"$case_dir/calls" || return 1
  [ "$l" = "gh $1" ]
}
# calls_are <n>: gh was called n times.
calls_are() { [ "$(wc -l <"$case_dir/calls")" -eq "$1" ]; }
# gh_cache_is <value>: gh ran, and got that XDG_CACHE_HOME at every call.
gh_cache_is() {
  local l
  [ -s "$case_dir/gh-cache" ] || return 1
  while IFS= read -r l; do
    if [ "$l" != "$1" ]; then return 1; fi
  done <"$case_dir/gh-cache"
}
# token_cache_is <value>: gh-app-token got that XDG_CACHE_HOME.
token_cache_is() { [ -f "$case_dir/token-cache" ] && [ "$(<"$case_dir/token-cache")" = "$1" ]; }
warned() { says "gh-app: warning: gh's cache directory"; }
# alt: the directory that takes the place of gh's cache directory.
uid="$(id -u)"
alt() { echo "$tmp/gh-app-cache-$uid"; }
# empty_dir <dir>: the directory exists and holds nothing, hidden or not.
empty_dir() { [ -d "$1" ] && [ -z "$(ls -A "$1")" ]; }
# unwritable_home: gh's cache directory can't be made, by any user: the home
# is a regular file.
unwritable_home() {
  : >"$case_dir/file"
  home="$case_dir/file"
}

# (v) the PR: the approver asked for a review, then auto-merge turned on
# through the checks `pr merge --auto` makes, in that order.
for sub in create new; do
  create_case
  run pr "$sub" --title t --body b
  check "(v) pr $sub: exit 0" exits 0
  check "(v) ... the approver is asked, before the session's words" first_call_is "pr $sub --reviewer derekjw --title t --body b"
  check "(v) ... the URL, and only it, on stdout" [ "$out" = "$url" ]
  check "(v) ... nothing on stderr" [ ! -s "$case_dir/stderr" ]
  check "(v) ... the new PR was read by its number and repository" called "gh pr view 12 --repo $slug --json"
  check "(v) ... the rules were read" called "api repos/$slug/rules/branches/main"
  check "(v) ... auto-merge turned on, squashing, pinned to the head" call_is "$auto_call"
  check "(v) ... and nothing else called" calls_are 4
  check "(v) ... as the App" [ "$(<"$case_dir/token")" = stub-token ]
done
# What gh says about the merge goes to stderr: stdout stays the URL.
create_case
echo "auto-merge enabled" >"$case_dir/merge.out"
run pr create --title t --body b
check "(v) gh pr merge's own words: not on stdout" [ "$out" = "$url" ]
check "(v) ... on stderr" says "auto-merge enabled"
check "(v) ... exit 0" exits 0
# gh's stdin is the caller's: a body read from it arrives.
create_case
: >"$case_dir/create-stdin"
run pr create --title t --body-file - <<<"the body"
check "(v) --body-file -: gh reads the caller's stdin" [ "$(<"$case_dir/create-stdin")" = "the body" ]
check "(v) ... and auto-merge is on" call_is "$auto_call"
# The repository comes from the URL gh printed, not from -R or the branch.
create_case
slug_kept="$slug"
url_kept="$url"
slug=Other-Org/r.x_y
url="https://github.com/$slug/pull/12"
echo "$url" >"$case_dir/create.out"
pr_json OPEN false app/coldlogic-ai true >"$case_dir/pr.json"
run pr create --title t --body b -R other-org/r.x_y
check "(v) another repository: exit 0" exits 0
check "(v) ... read there" called "gh pr view 12 --repo Other-Org/r.x_y --json"
check "(v) ... auto-merge turned on there" call_is "pr merge 12 --repo Other-Org/r.x_y --auto --squash --match-head-commit $head"
slug="$slug_kept"
url="$url_kept"
# Words with spaces and option-like values reach gh as they were given.
create_case
run pr create --title "fix: a b" --body "-d is fine; so is --web"
check "(v) values with spaces: passed as given" first_call_is "pr create --reviewer derekjw --title fix: a b --body -d is fine; so is --web"
check "(v) ... auto-merge on" call_is "$auto_call"

# (t) a draft and --web are refused by the arguments alone, in every
# spelling gh reads, before gh runs.
for spelling in "--draft" "-d" "--draft=true" "--draft=1" "--draft=t" "--draft=T" "--draft=TRUE" "--draft=True" "-d=true" "-d=1" "-d=" "-fd" "-df" "-dt x" "-fd=True" "-dfr alice" "--draft=false --draft" "--draft=false -d" "-d=false -d" "--title x -d" "-t x --body y --draft" "--title=-x -d" "-t=x -d" "-tx -d" "-R o/r -d" "-Ro/r -d" "-B main -d" "-fd -r alice" "--fill --draft --help" "-d -h" "--dry-run --draft"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(t) pr create $spelling: refused as a draft" refused "opens ready for review, not as a draft"
  check "(t) pr create $spelling: gh never ran" no_calls
done
for spelling in "--web" "-w" "--web=true" "-w=1" "-fw" "-wf" "--web=false -w" "--title x -w" "-w --help"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(t) pr create $spelling: refused as --web" refused "the browser would open the PR as you"
  check "(t) pr create $spelling: gh never ran" no_calls
done
for spelling in "--draft" "-fd" "-w"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr new $spelling
  check "(t) pr new $spelling: refused" refused "gh-app: refusing pr new $spelling"
  check "(t) pr new $spelling: gh never ran" no_calls
done
create_case
run pr create --title t -fd
check "(t) the refusal names the word" refused "gh-app: refusing pr create -fd;"
# Not a draft, not --web: an option set to false (the last occurrence
# wins), an option's value in each spelling, and anything after `--`.
for spelling in "--draft=false" "-d=false" "-d=0" "-d=f" "--draft=F" "--draft=FALSE" "--draft=False" "--draft=no" "--draft --draft=false" "-d -d=false" "-d --draft=0" "-fd=false" "--web=false" "-w=false" "-w -w=0" "--title -d" "--title --draft" "--title=-d" "--title=--draft" "-t -d" "-t-d" "-t=-d" "-ft -d" "-ft-d" "--body -w" "-b --web" "-b-d" "-b=-d" "-F -d" "-H -d" "-B -d" "-a -d" "-l -d" "-m -d" "-p -d" "-T -d" "-R -d" "--assignee -d" "--attach -d" "--base -d" "--body-file -d" "--head -d" "--label -d" "--milestone -d" "--project -d" "--recover -d" "--repo -d" "--template -d" "--assignee=-d" "--fill -- -d" "-- --draft" "--fill -- --web" "-Hd" "-ld" "-Rd/w"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(t) pr create $spelling: not a draft, passed to gh" first_call_is "pr create --reviewer derekjw $spelling"
  check "(t) pr create $spelling: auto-merge on" call_is "$auto_call"
  check "(t) pr create $spelling: exit 0" exits 0
done

# (u) the approver is asked for a review only when no reviewer is given.
for spelling in "-r alice" "-ralice" "-r=alice" "--reviewer alice" "--reviewer=alice" "-fr alice" "-fralice" "-fr=alice" "--reviewer alice,bob" "-r alice -r bob" "--title t -r o/team" "--reviewer -d" "-r -d" "-r-d" "-r=" "--reviewer= -r alice"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(u) pr create $spelling: a reviewer given, passed as given" first_call_is "pr create $spelling"
  check "(u) pr create $spelling: no other reviewer" never "derekjw"
  check "(u) pr create $spelling: auto-merge on" call_is "$auto_call"
done
# A value that looks like a reviewer option isn't one, nor is anything
# after `--`, nor a reviewer option with an empty value.
for spelling in "--title -r" "-t -r --body x" "--title=-ralice" "-b -ralice" "--body --reviewer=alice" "--body=--reviewer=alice" "-t-ralice" "--label -r" "-l -r" "--fill -- -r alice" "--fill -- --reviewer=alice" "--reviewer=" "--fill" "-f"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(u) pr create $spelling: no reviewer given, the approver is asked" first_call_is "pr create --reviewer derekjw $spelling"
done
create_case
run pr create --title t -r ""
check "(u) -r with an empty value: the approver is asked" first_call_is "pr create --reviewer derekjw --title t -r "
create_case
run pr create --title t --reviewer ""
check "(u) --reviewer with an empty value: the approver is asked" first_call_is "pr create --reviewer derekjw --title t --reviewer "
create_case
GH_APP_APPROVER=alice run pr create --title t --body b
check "(u) GH_APP_APPROVER names the approver" first_call_is "pr create --reviewer alice --title t --body b"
create_case
GH_APP_APPROVER="-d" run pr create --title t --body b
check "(u) an approver that looks like an option is still one value" first_call_is "pr create --reviewer -d --title t --body b"
create_case
GH_APP_APPROVER="" run pr create --title t --body b
check "(u) an empty GH_APP_APPROVER: the default approver" first_call_is "pr create --reviewer derekjw --title t --body b"

# (w) the PR is open and auto-merge isn't on: the URL on stdout, the reason
# on stderr, exit 1; and the command to run, unless it would be refused too.
# created_not_auto <reason>: a read or the merge call failed.
created_not_auto() {
  exits 1 && [ "$out" = "$url" ] && says "$1" && says "$url is open, but auto-merge is NOT on, for the reason above" &&
    says "Don't create it again" && says "$retry"
}
# created_refused <reason> <why>: a check refused. Its own reason, then the
# closing line with why, and no command to run.
created_refused() {
  exits 1 && [ "$out" = "$url" ] && says "$1" && refused_line "$2"
}
refused_line() {
  says "gh-app: $url is open, but auto-merge is NOT on: $1. Don't create it again" && not_says "run:" && not_says "gh-app pr merge"
}
no_rule="$slug's main rules don't require an approval that a push dismisses"
create_case
: >"$case_dir/merge-fail"
run pr create --title t --body b
check "(w) GitHub refuses auto-merge: URL, reason, retry, exit 1" created_not_auto "auto-merge is not allowed for this repository"
check "(w) ... it was tried, pinned to the head" call_is "$auto_call"
create_case
echo '[{"type":"pull_request","parameters":{"required_approving_review_count":1,"dismiss_stale_reviews_on_push":false}}]' >"$case_dir/rules.json"
run pr create --title t --body b
check "(w) rules don't dismiss approvals on push: URL, why, no retry, exit 1" created_refused "gh-app: $no_rule; turn on auto-merge by hand" "$no_rule"
check "(w) ... no merge call" never "pr merge"
create_case
echo '[]' >"$case_dir/rules.json"
run pr create --title t --body b
check "(w) no rules at all: URL, why, no retry, exit 1" created_refused "gh-app: $no_rule; turn on auto-merge by hand" "$no_rule"
check "(w) ... no merge call" never "pr merge"
create_case
rm "$case_dir/rules.json"
run pr create --title t --body b
check "(w) rules unreadable: URL, retry, exit 1" created_not_auto "gh-app: "
check "(w) ... no merge call" never "pr merge"
create_case
rm "$case_dir/pr.json"
run pr create --title t --body b
check "(w) the new PR can't be read: URL, reason, retry, exit 1" created_not_auto "no pull requests found"
check "(w) ... no rules read, no merge call" eval 'never "api " && never "pr merge"'
# A draft the reading of the words missed is still caught at the PR.
create_case
pr_json OPEN true app/coldlogic-ai true >"$case_dir/pr.json"
run pr create --title t --body b
check "(w) the new PR is a draft: URL, why, no retry, exit 1" created_refused "gh-app: $url is a draft" "it is a draft"
check "(w) ... no merge call" never "pr merge"
create_case
pr_json OPEN false derekjw false >"$case_dir/pr.json"
run pr create --title t --body b
check "(w) the PR printed isn't the App's: URL, why, no retry, exit 1" created_refused "was opened by derekjw, not the App" "the App didn't open it"
check "(w) ... no merge call" never "pr merge"
# A refusal when gh failed after the URL too: exit 1, and still no retry.
create_case
echo 3 >"$case_dir/create-fail"
echo '[]' >"$case_dir/rules.json"
run pr create --title t --body b
check "(w) gh fails after the URL and the rules refuse: URL, why, no retry, exit 1" created_refused "$no_rule" "$no_rule"
# `pr merge` refuses in its own words, with nothing after them.
# merge_says <line>: exit 1 with exactly that on stderr.
merge_says() { exits 1 && [ "$(<"$case_dir/stderr")" = "$1" ]; }
create_case
echo '[]' >"$case_dir/rules.json"
run pr merge --auto --squash 12
check "(w) pr merge, rules: its message alone" merge_says "gh-app: $no_rule; turn on auto-merge by hand"
create_case
pr_json OPEN true app/coldlogic-ai true >"$case_dir/pr.json"
run pr merge --auto --squash 12
check "(w) pr merge, draft: its message alone" merge_says "gh-app: $url is a draft"
create_case
pr_json OPEN false derekjw false >"$case_dir/pr.json"
run pr merge --auto --squash 12
check "(w) pr merge, not the App's: its message alone" merge_says "gh-app: $url was opened by derekjw, not the App; only its own PRs merge from a session"
# gh fails and prints no URL: nothing was created, so its exit code passes
# through and nothing else is called.
for gh_code in 1 4; do
  create_case
  rm "$case_dir/create.out"
  echo "$gh_code" >"$case_dir/create-fail"
  run pr create --title t --body b
  check "(w) gh fails ($gh_code) with no URL: its exit code" exits "$gh_code"
  check "(w) ... its message" says "gh: pull request create failed"
  check "(w) ... nothing on stdout" [ -z "$out" ]
  check "(w) ... only gh pr create was called" calls_are 1
  check "(w) ... and no word about auto-merge" not_says "auto-merge"
done
# gh fails after creating the PR (it printed the URL): auto-merge is still
# turned on, and gh's exit code still shows.
create_case
echo 3 >"$case_dir/create-fail"
run pr create --title t --body b
check "(w) gh fails (3) after printing the URL: its exit code" exits 3
check "(w) ... the URL on stdout" [ "$out" = "$url" ]
check "(w) ... auto-merge turned on all the same" call_is "$auto_call"
check "(w) ... says the PR is open, with auto-merge on" says "$url is open with auto-merge on, but gh pr create failed (exit 3)"
check "(w) ... and not to create it again" says "Don't create it again"
create_case
echo 3 >"$case_dir/create-fail"
: >"$case_dir/merge-fail"
run pr create --title t --body b
check "(w) gh fails after the URL and auto-merge is refused: URL, retry, exit 1" created_not_auto "auto-merge is not allowed for this repository"
# gh succeeds and stdout isn't one PR URL: no PR is known, nothing merged.
create_case
: >"$case_dir/create.out"
run pr create --title t --body b
check "(w) gh prints nothing: exit 1" exits 1
check "(w) ... says no URL was printed" says "printed no pull request URL, so auto-merge was NOT turned on"
check "(w) ... only gh pr create was called" calls_are 1
for printed in "https://github.com/o/r/issues/5" "https://example.com/o/r/pull/5" "http://github.com/o/r/pull/5" "$url/files" "https://github.com/o/r/pull/0" "https://github.com/o/r/pull/5x" "https://github.com/o/../pull/5/pull/5" "see $url" "$url and more"; do
  create_case
  echo "$printed" >"$case_dir/create.out"
  run pr create --title t --body b
  check "(w) gh prints '$printed': exit 1" exits 1
  check "(w) ... shown as printed" [ "$out" = "$printed" ]
  check "(w) ... says no URL was printed" says "printed no pull request URL"
  check "(w) ... only gh pr create was called" calls_are 1
done
create_case
printf 'a warning\n%s\n' "$url" >"$case_dir/create.out"
run pr create --title t --body b
check "(w) a line before the URL: not read as the PR, exit 1" exits 1
check "(w) ... only gh pr create was called" calls_are 1
create_case
printf '%s\nhttps://github.com/o/r/pull/9\n' "$url" >"$case_dir/create.out"
run pr create --title t --body b
check "(w) two URLs: neither read as the PR, exit 1" exits 1
check "(w) ... only gh pr create was called" calls_are 1
# stdout can't be written: the PR is open, so auto-merge is still turned on,
# or reported, and the URL goes to stderr.
# run_unwritable <args...>: as run, with stdout closed (unwritable=-) or on
# the descriptor $unwritable names. SIGPIPE gets its default action, which a
# parent that ignores it would otherwise pass down.
unwritable=-
run_unwritable() {
  code=0
  out=""
  env --default-signal=PIPE STUB_DIR="$case_dir" STUB_SLUG="$slug" HOME="$case_dir/home" \
    TMPDIR="$case_dir/tmp" GH_APP_KEY="$key" PATH="$stubs:$outer_path" \
    "$bash_bin" -o errexit -o nounset -o pipefail "$script" "$@" \
    2>"$case_dir/stderr" 1>&"$unwritable" || code=$?
}
create_case
run_unwritable pr create --title t --body b
check "(w) stdout closed: exit 1" exits 1
check "(w) ... auto-merge turned on all the same" call_is "$auto_call"
check "(w) ... the URL on stderr" says "couldn't write to stdout; gh pr create printed: $url"
create_case
: >"$case_dir/merge-fail"
run_unwritable pr create --title t --body b
check "(w) stdout closed and auto-merge refused: exit 1" exits 1
check "(w) ... not to create it again, and the command to run" says "Don't create it again; once that is fixed, $retry"
create_case
echo '[]' >"$case_dir/rules.json"
run_unwritable pr create --title t --body b
check "(w) stdout closed and the rules refuse: exit 1" exits 1
check "(w) ... why, and no retry" refused_line "$no_rule"
create_case
echo 3 >"$case_dir/create-fail"
run_unwritable pr create --title t --body b
check "(w) stdout closed and gh failed after the URL: gh's exit code" exits 3
create_case
echo "Would have created a Pull Request with:" >"$case_dir/create.out"
run_unwritable pr create --dry-run --title t --body b
check "(w) stdout closed in a dry run: exit 1" exits 1
# A pipe whose reader has gone: writing to it raises SIGPIPE.
create_case
exec 8> >(:)
wait "$!"
unwritable=8
run_unwritable pr create --title t --body b
exec 8>&-
check "(w) stdout's reader gone: exit 1" exits 1
check "(w) ... auto-merge turned on all the same" call_is "$auto_call"
check "(w) ... the URL on stderr" says "couldn't write to stdout; gh pr create printed: $url"

# (x) help prints gh's help and creates nothing: gh gets `pr create --help`
# and none of the session's words, with no key needed and no token.
for spelling in "--help" "-h" "--title x --help" "--title x --body y -h" "-fh" "-hf" "--help=true" "-h=1" "-R o/r -h" "--help=false --help" "-h -- x"; do
  for sub in create new; do
    create_case
    key="$case_dir/missing.pem"
    # shellcheck disable=SC2086 # the words are separate arguments
    run pr "$sub" $spelling
    check "(x) pr $sub $spelling (help): exit 0" exits 0
    check "(x) pr $sub $spelling (help): gh gets only its help" first_call_is "pr $sub --help"
    check "(x) pr $sub $spelling (help): and is called once" calls_are 1
    check "(x) pr $sub $spelling (help): no token asked for" [ ! -e "$case_dir/token-called" ]
    check "(x) pr $sub $spelling (help): gh got no App token" [ "$(<"$case_dir/token")" = unset ]
  done
done
# Help as a value, set to false, or after `--` isn't help: the PR is made.
for spelling in "--title -h --body x" "-t --help -b x" "--title=--help" "-t-h" "--help=false --title x" "-h=false --title x" "--help --help=0" "--fill -- -h" "--fill -- --help"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(x) pr create $spelling (not help): passed to gh as the App" first_call_is "pr create --reviewer derekjw $spelling"
  check "(x) pr create $spelling (not help): auto-merge on" call_is "$auto_call"
  check "(x) pr create $spelling (not help): with the App's token" [ "$(<"$case_dir/token")" = stub-token ]
done
# A dry run creates nothing: gh's text and exit code, and no auto-merge,
# even when a line of the text is a PR's URL.
for spelling in "--dry-run --title t --body b" "--dry-run=true --title t --body b" "--title t --body b --dry-run=1" "--dry-run=false --dry-run -f"; do
  create_case
  printf 'Would have created a Pull Request with:\nTitle: t\n%s\n' "$url" >"$case_dir/create.out"
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(x) pr create $spelling (dry run): exit 0" exits 0
  check "(x) pr create $spelling (dry run): the approver shows in what gh would send" first_call_is "pr create --reviewer derekjw $spelling"
  check "(x) pr create $spelling (dry run): gh's text on stdout" [ "$out" = "Would have created a Pull Request with:"$'\n'"Title: t"$'\n'"$url" ]
  check "(x) pr create $spelling (dry run): nothing on stderr" [ ! -s "$case_dir/stderr" ]
  check "(x) pr create $spelling (dry run): only gh pr create was called" calls_are 1
done
create_case
echo "Would have created a Pull Request with:" >"$case_dir/create.out"
echo 2 >"$case_dir/create-fail"
run pr create --dry-run --title t --body b
check "(x) a dry run that fails: gh's exit code" exits 2
check "(x) ... only gh pr create was called" calls_are 1
# A dry run set to false, or as a value, is a real create.
for spelling in "--dry-run=false --title t --body b" "--dry-run --dry-run=0 -f" "--title --dry-run --body b"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run pr create $spelling
  check "(x) pr create $spelling (no dry run): auto-merge on" call_is "$auto_call"
done
# Read as a dry run, and gh opened a PR all the same: all of stdout is its
# URL, so auto-merge is still turned on.
create_case
run pr create --dry-run --title t --body b
check "(x) a dry run that printed only a PR URL: auto-merge on" call_is "$auto_call"

# (y) the key and the token: a create needs them, its refusals don't.
for missing in key token; do
  create_case
  if [ "$missing" = key ]; then key="$case_dir/missing.pem"; else : >"$case_dir/token-fail"; fi
  run pr create --title t --body b
  check "(y) pr create, no $missing: exit 1" exits 1
  check "(y) ... gh never ran, so no PR as anyone else" no_calls
  check "(y) ... nothing on stdout" [ -z "$out" ]
  for spelling in "--draft" "-fd" "--web" "-t x -w"; do
    create_case
    if [ "$missing" = key ]; then key="$case_dir/missing.pem"; else : >"$case_dir/token-fail"; fi
    # shellcheck disable=SC2086 # the words are separate arguments
    run pr create $spelling
    check "(y) pr create $spelling, no $missing: refused" refused "gh-app: refusing pr create"
    check "(y) ... not for the $missing" eval '! says "private key not found" && ! says "stub failure"'
    check "(y) ... gh never ran" no_calls
    check "(y) ... no token asked for" [ ! -e "$case_dir/token-called" ]
  done
done

# ------------------------------------------------------------- gh's cache --
# (n) gh's cache directory can be written: gh gets XDG_CACHE_HOME as it was,
# and nothing is made or left anywhere.
fresh
run issue view 5
check "(n) a cache that can be written: exit 0" exits 0
check "(n) ... gh's XDG_CACHE_HOME stays unset" gh_cache_is unset
check "(n) ... and the token's" token_cache_is unset
check "(n) ... nothing on stderr" [ ! -s "$case_dir/stderr" ]
check "(n) ... nothing under TMPDIR" empty_dir "$tmp"
check "(n) ... nothing left in the home" empty_dir "$home"
fresh
unwritable_home
xdg="$case_dir/xdg"
mkdir "$xdg"
run issue view 5
check "(n) the caller's own cache: gh gets it" gh_cache_is "$case_dir/xdg"
check "(n) ... nothing left in it" empty_dir "$case_dir/xdg"
check "(n) ... nothing under TMPDIR" empty_dir "$tmp"
fresh
xdg=""
run issue view 5
check "(n) an empty XDG_CACHE_HOME, a home that can be written: gh gets it" gh_cache_is ""
check "(n) ... nothing under TMPDIR" empty_dir "$tmp"
fresh
xdg=rel
cwd="$case_dir"
run issue view 5
check "(n) a relative XDG_CACHE_HOME: gh gets it" gh_cache_is rel
check "(n) ... it isn't made" [ ! -e "$case_dir/rel" ]
check "(n) ... nothing under TMPDIR" empty_dir "$tmp"

# gh's cache directory can't be written: gh gets the one under TMPDIR, and
# the token still gets the caller's.
fresh
unwritable_home
run issue view 5
check "(n) a cache that can't be written: exit 0" exits 0
check "(n) ... gh gets the directory under TMPDIR" gh_cache_is "$(alt)"
check "(n) ... the token's stays unset" token_cache_is unset
check "(n) ... its mode is 700" [ "$(stat -c %a "$(alt)")" = 700 ]
check "(n) ... nothing on stderr" [ ! -s "$case_dir/stderr" ]
check "(n) ... nothing on stdout" [ -z "$out" ]
check "(n) ... passed to gh as given" call_is "issue view 5"
# Again, with the directory there. When the first call made none, the checks
# fail, not the test.
: >"$(alt)/kept" || true
run issue view 5
check "(n) a second call: the same directory" gh_cache_is "$(alt)"
check "(n) ... with what was in it" [ -e "$(alt)/kept" ]
fresh
unwritable_home
xdg="$case_dir/file/sub"
run issue view 5
check "(n) the caller's own cache can't be written: gh gets the directory under TMPDIR" gh_cache_is "$(alt)"
check "(n) ... the token gets the caller's" token_cache_is "$case_dir/file/sub"
fresh
unwritable_home
xdg=""
run issue view 5
check "(n) an empty XDG_CACHE_HOME, a home that can't be written: gh gets the directory under TMPDIR" gh_cache_is "$(alt)"
check "(n) ... the token gets the caller's" token_cache_is ""
fresh
: >"$case_dir/file"
xdg=file/sub
cwd="$case_dir"
run issue view 5
check "(n) a relative XDG_CACHE_HOME that can't be written: gh gets an absolute path" gh_cache_is "$(alt)"
create_case
unwritable_home
run pr create --title t --body b
check "(n) pr create: exit 0" exits 0
check "(n) ... the URL, and only it, on stdout" [ "$out" = "$url" ]
check "(n) ... every gh call gets the directory under TMPDIR" gh_cache_is "$(alt)"
check "(n) ... auto-merge on" call_is "$auto_call"
check "(n) ... nothing on stderr" [ ! -s "$case_dir/stderr" ]

# A directory that isn't private, or can't be made: not used, with a warning.
fresh
unwritable_home
mkdir -m 755 "$(alt)"
run issue view 5
check "(n) a directory open to others: exit 0" exits 0
check "(n) ... not used" gh_cache_is unset
check "(n) ... says so" warned
check "(n) ... naming it" says "$(alt)"
check "(n) ... nothing on stdout" [ -z "$out" ]
check "(n) ... its mode isn't changed" [ "$(stat -c %a "$(alt)")" = 755 ]
check "(n) ... gh was called once" calls_are 1
fresh
unwritable_home
mkdir -m 700 "$case_dir/real"
ln -s "$case_dir/real" "$(alt)"
run issue view 5
check "(n) a link: not used" gh_cache_is unset
check "(n) ... says so" warned
check "(n) ... nothing written through it" empty_dir "$case_dir/real"
fresh
unwritable_home
: >"$(alt)"
run issue view 5
check "(n) a file: not used" gh_cache_is unset
check "(n) ... says so" warned
check "(n) ... exit 0" exits 0
# A directory another user owns can't be made here, so `stat` reports one.
fresh
unwritable_home
mkdir -m 700 "$(alt)"
mkdir "$case_dir/bin"
printf '#!%s\necho "directory:%s:700"\n' "$bash_bin" "$((uid + 1))" >"$case_dir/bin/stat"
chmod +x "$case_dir/bin/stat"
run issue view 5
check "(n) another user's directory: not used" gh_cache_is unset
check "(n) ... says so" warned
fresh
unwritable_home
tmp="$case_dir/none/x"
run issue view 5
check "(n) a TMPDIR that doesn't exist: not used" gh_cache_is unset
check "(n) ... says so" warned
check "(n) ... and isn't made" [ ! -e "$case_dir/none" ]
fresh
unwritable_home
tmp=rel
cwd="$case_dir"
run issue view 5
check "(n) a relative TMPDIR: not used" gh_cache_is unset
check "(n) ... says so" warned
check "(n) ... and isn't made" [ ! -e "$case_dir/rel" ]
fresh
unwritable_home
tmp="$case_dir/tmp/"
run issue view 5
check "(n) a TMPDIR with a trailing slash: used without it" gh_cache_is "$case_dir/tmp/gh-app-cache-$uid"
# gh's own result stands.
fresh
unwritable_home
mkdir -m 755 "$(alt)"
rm "$case_dir/pr.json"
run pr view 12
check "(n) refused, and gh fails: gh's exit code" exits 1
check "(n) ... gh's message" says "no pull requests found"
check "(n) ... and the warning" warned
check "(n) ... nothing on stdout" [ -z "$out" ]
# A call its arguments refuse makes nothing.
fresh
unwritable_home
run pr approve abc
check "(n) pr approve abc: refused by its arguments" refused "gh-app: usage: gh-app pr approve"
check "(n) ... nothing made under TMPDIR" empty_dir "$tmp"
# A dangling link where a directory should be: gh couldn't make it either.
fresh
ln -s "$case_dir/nowhere" "$case_dir/link"
home="$case_dir/link"
run issue view 5
check "(n) a home that is a dangling link: gh gets the directory under TMPDIR" gh_cache_is "$(alt)"
# A relative TMPDIR that exists is refused for being relative.
fresh
unwritable_home
mkdir "$case_dir/rel"
tmp=rel
cwd="$case_dir"
run issue view 5
check "(n) a relative TMPDIR that exists: not used" gh_cache_is unset
check "(n) a relative TMPDIR that exists: says so" warned
check "(n) a relative TMPDIR that exists: nothing made in it" empty_dir "$case_dir/rel"
# A file with the right mode is refused for being a file.
fresh
unwritable_home
: >"$(alt)"
chmod 700 "$(alt)"
run issue view 5
check "(n) a file with mode 700: not used" gh_cache_is unset
check "(n) a file with mode 700: says so" warned
# All of what stat prints must match.
fresh
unwritable_home
mkdir -m 700 "$(alt)"
mkdir "$case_dir/bin"
printf '#!%s\necho "directory:%s:7000"\n' "$bash_bin" "$uid" >"$case_dir/bin/stat"
chmod +x "$case_dir/bin/stat"
run issue view 5
check "(n) more after the mode than expected: not used" gh_cache_is unset
check "(n) more after the mode than expected: says so" warned
# A sandbox that refuses the open where the mode allows it.
fresh
mkdir "$case_dir/bin"
printf '#!%s\necho "mktemp: refused" >&2\nexit 1\n' "$bash_bin" >"$case_dir/bin/mktemp"
chmod +x "$case_dir/bin/mktemp"
run issue view 5
check "(n) a probe refused in a writable home: gh gets the directory under TMPDIR" gh_cache_is "$(alt)"
check "(n) a probe refused in a writable home: nothing on stderr" [ ! -s "$case_dir/stderr" ]
# run_no_stderr <closed|gone> <args...>: as run, with stderr closed, or a
# pipe whose reader has gone. Nothing is captured from it, so the case's
# `stderr` is empty. The pipe is a FIFO opened for reading by this shell only,
# which then closes that end: there is no reader process to race with.
# SIGPIPE gets its default action, as in run_unwritable.
run_no_stderr() {
  local to=-
  code=0
  : >"$case_dir/stderr"
  if [ "$1" = gone ]; then
    mkfifo "$case_dir/fifo"
    exec 7<>"$case_dir/fifo"
    exec 8>"$case_dir/fifo"
    exec 7>&-
    to=8
  fi
  shift
  out="$(
    env --default-signal=PIPE ${cwd:+-C "$cwd"} STUB_DIR="$case_dir" STUB_SLUG="$slug" HOME="$home" \
      TMPDIR="$tmp" GH_APP_KEY="$key" PATH="$stubs:$outer_path" \
      "$bash_bin" -o errexit -o nounset -o pipefail "$script" "$@" 2>&"$to"
  )" || code=$?
  exec 8>&-
}
# A warning that can't be printed doesn't stop gh.
for stream in closed gone; do
  for warning in refused relative; do
    fresh
    unwritable_home
    case "$warning" in
      refused) mkdir -m 755 "$(alt)" ;;
      relative)
        tmp=rel
        cwd="$case_dir"
        ;;
    esac
    run_no_stderr "$stream" issue view 5
    check "(n) stderr $stream, the $warning warning: exit 0" exits 0
    check "(n) stderr $stream, the $warning warning: gh ran" call_is "issue view 5"
    check "(n) stderr $stream, the $warning warning: its cache as it was" gh_cache_is unset
  done
done
# The walk up from a missing directory ends at `/`, not at the current
# directory. The stand-ins for mktemp and mkdir make nothing, so no user and
# no mutant of the script leaves anything in `/` through them.
if [ "$uid" = 0 ]; then
  echo "skip (n) a missing directory in /: uid 0"
else
  fresh
  mkdir -m 700 "$(alt)"
  xdg=/gh-app-test-no-such-dir
  cwd="$case_dir"
  mkdir "$case_dir/bin"
  printf '#!%s\nprintf "%%s\\n" "${@: -1}" >"$STUB_DIR/probed"\nexit 1\n' "$bash_bin" >"$case_dir/bin/mktemp"
  printf '#!%s\nexit 1\n' "$bash_bin" >"$case_dir/bin/mkdir"
  chmod +x "$case_dir/bin/mktemp" "$case_dir/bin/mkdir"
  run issue view 5
  check "(n) a missing directory in /: the probe is in /" [ "$(<"$case_dir/probed")" = "//.gh-app-probe.XXXXXX" ]
  check "(n) a missing directory in /: gh gets the directory under TMPDIR" gh_cache_is "$(alt)"
  check "(n) a missing directory in /: it isn't made" [ ! -e /gh-app-test-no-such-dir ]
fi
# The nearest thing to a sandbox's refusal: a directory that can't be written.
if [ "$uid" = 0 ]; then
  echo "skip (n) a read-only cache: uid 0 ignores modes"
else
  fresh
  mkdir -p "$home/.cache/gh"
  chmod 555 "$home/.cache/gh"
  run issue view 5
  check "(n) a read-only cache: gh gets the directory under TMPDIR" gh_cache_is "$(alt)"
  chmod 755 "$home/.cache/gh"
fi

# ------------------------------------------------------------ everything else --
fresh
run issue view 5 --json title
check "(p) another command: exit 0" exits 0
check "(p) ... passed to gh as given" call_is "issue view 5 --json title"
check "(p) ... as the App" [ "$(<"$case_dir/token")" = stub-token ]
check "(p) ... and only that" [ "$(wc -l <"$case_dir/calls")" -eq 1 ]
# Only `pr create` and `pr new` get the reviewer and auto-merge.
for other in "issue create --title t --body b" "pr comment 12 --body b" "pr edit 12 --title t" "repo create x"; do
  create_case
  # shellcheck disable=SC2086 # the words are separate arguments
  run $other
  check "(p) $other: passed to gh as given" first_call_is "$other"
  check "(p) $other: and only that" calls_are 1
done

fresh
key="$case_dir/missing.pem"
run pr approve 12
check "(q) no key: exit 1" exits 1
check "(q) ... names the path" says "gh-app: private key not found at $case_dir/missing.pem"
check "(q) ... nothing on stdout" [ -z "$out" ]
check "(q) ... gh never ran" no_calls
fresh
: >"$case_dir/token-fail"
run pr approve 12
check "(q) no token: exit 1" exits 1
check "(q) ... gh never ran" no_calls

# (r) an option before the command or subcommand would hide it from the
# checks: refused. Help passes through.
for spelling in "pr -R o/r review 12 --approve" "pr --repo=o/r approve 12" "pr -R o/r merge 12 --squash" "pr -R o/r create --draft" "pr --repo=o/r new -d" "-R o/r pr review 12 --approve" "--repo o/r issue view 5"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run $spelling
  check "(r) $spelling: refused" refused "before the subcommand; put options after it"
  check "(r) $spelling: gh never ran" no_calls
done
for spelling in "pr --help" "pr -h" "--help" "--version"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run $spelling
  check "(r) $spelling: passed to gh" call_is "$spelling"
done

# (z) a help or version option with words after it, or an empty word, where
# the command or `pr`'s subcommand goes: gh would still find the subcommand
# behind it. Refused before gh runs, needing no key.
# hidden <text> <args...>: refused with the text, with the key and without.
hidden() {
  local text="$1" with
  shift
  for with in "with the key" "no key"; do
    create_case
    if [ "$with" = "no key" ]; then key="$case_dir/missing.pem"; fi
    run "$@"
    check "(z) ${*@Q}, $with: refused" refused "$text"
    check "(z) ... gh never ran" no_calls
    check "(z) ... no token asked for" [ ! -e "$case_dir/token-called" ]
  done
}
for opt in -h --help --version; do
  text="refusing words after $opt before the subcommand"
  hidden "$text" "$opt" pr merge 12 --admin --help=false
  hidden "$text" "$opt" pr create --draft --help=false
  hidden "$text" "$opt" pr new -d --help=false
  hidden "$text" "$opt" pr review 12 --approve --help=false
  hidden "$text" "$opt" pr
  hidden "$text" "$opt" ""
  hidden "$text" pr "$opt" merge 12 --admin --help=false
  hidden "$text" pr "$opt" create --draft --help=false
  hidden "$text" pr "$opt" new -d --help=false
  hidden "$text" pr "$opt" review 12 --approve --help=false
  hidden "$text" pr "$opt" --help=false
  hidden "$text" pr "$opt" ""
done
text="refusing an empty word where the command or subcommand goes"
hidden "$text" ""
hidden "$text" "" pr merge --admin
hidden "$text" "" pr create --draft
hidden "$text" "" pr new -d
hidden "$text" "" pr review --approve
hidden "$text" "" issue view 5
hidden "$text" "" "" pr merge --admin
hidden "$text" pr ""
hidden "$text" pr "" merge --admin
hidden "$text" pr "" create
hidden "$text" pr "" create --draft
hidden "$text" pr "" new -d
hidden "$text" pr "" review --approve
hidden "$text" pr "" --help
# Alone, or as the last word, they pass; so do no words at all.
for spelling in "-h" "--help" "--version" "pr -h" "pr --help" "pr --version" "pr" "" "issue --help" "issue view 5 --help" "pr view 12 -h"; do
  fresh
  # shellcheck disable=SC2086 # the words are separate arguments
  run $spelling
  check "(z) '$spelling': exit 0" exits 0
  check "(z) '$spelling': passed to gh as given" first_call_is "$spelling"
done

# (s) refusals by the arguments alone need no key and mint no token.
for spelling in "pr review 12 --approve" "pr approve abc" "pr approve 12 --body x" "pr -R o/r review 12"; do
  for missing in key token; do
    fresh
    if [ "$missing" = key ]; then key="$case_dir/missing.pem"; else : >"$case_dir/token-fail"; fi
    # shellcheck disable=SC2086 # the words are separate arguments
    run $spelling
    check "(s) $spelling, no $missing: refused" exits 1
    check "(s) ... by its arguments" says "gh-app: "
    check "(s) ... not for the $missing" eval '! says "private key not found" && ! says "stub failure"'
    check "(s) ... gh never ran" no_calls
  done
done

echo "$passed passed, $failed failed"
[ "$failed" = 0 ]
