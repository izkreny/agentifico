#!/usr/bin/env bash
# Regression bench for release-check.py. Run it after any edit to that file, or to
# version-check.py, whose version reading it loads.
#
# Every refusal has a case here because a check that has only ever been seen to pass
# is indistinguishable from one that passes on everything. The fixture is a bare
# repository standing in for origin and a clone to run in, with a stub gh on PATH that
# prints whatever issue JSON the case wrote.
set -euo pipefail

CHECK="$(cd "$(dirname "$0")" && pwd)/release-check.py"
SYNTH="$(mktemp -d)"
trap 'rm -rf "$SYNTH"' EXIT

ORIGIN="$SYNTH/origin.git"
WORK="$SYNTH/work"
ISSUE="$SYNTH/issue.json"
fails=0

# The fixture's own git calls read no configuration but their own, so signing, hooks or
# templates set up on the machine cannot stop the bench before a case has run.
fgit() {
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null git -C "$WORK" "$@"
}
ogit() {
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null git -C "$ORIGIN" "$@"
}

# The stub answers only the question every case asks, so a script asking about another
# issue or other fields fails every case rather than reading the same JSON.
mkdir -p "$SYNTH/bin"
cat > "$SYNTH/bin/gh" <<EOF
#!/usr/bin/env bash
want='issue view 7 --json state,stateReason,labels'
[ "\$*" = "\$want" ] || { echo "stub gh: asked \$*, wanted \$want" >&2; exit 1; }
exec cat "$ISSUE"
EOF
chmod +x "$SYNTH/bin/gh"

# sweep <state> <label> [<state reason>]
sweep() {
  local reason="${3:-COMPLETED}"
  [ "$1" = OPEN ] && reason=""
  printf '{"state":"%s","stateReason":"%s","labels":[{"name":"%s"}]}\n' "$1" "$reason" "$2" > "$ISSUE"
}

clear_tags() {
  fgit tag -l | while read -r t; do fgit tag -d "$t" > /dev/null; done
  ogit tag -l | while read -r t; do ogit tag -d "$t" > /dev/null; done
}

annotated() {
  local tag="$1" sha="$2" message="$3"
  printf '%b' "$message" > "$SYNTH/tag-message"
  fgit tag -a "$tag" "$sha" -F "$SYNTH/tag-message"
}

# expect <exit> <name> <must-say> [<must-not-say>] -- <release-check arguments>
expect() {
  local want="$1" name="$2" match="$3" absent=""
  shift 3
  if [ "$1" != "--" ]; then absent="$1"; shift; fi
  shift
  local out status
  set +e
  out="$(cd "$WORK" && PATH="$SYNTH/bin:$PATH" python3 "$CHECK" "$@" 2>&1)"
  status=$?
  set -e
  if [ "$status" != "$want" ]; then
    printf '  FAIL %s -> exit %s, wanted %s\n' "$name" "$status" "$want"
    printf '%s\n' "$out" | sed 's/^/       /'
    fails=$((fails + 1))
    return
  fi
  if ! printf '%s' "$out" | grep -qF -- "$match"; then
    printf '  FAIL %s -> exit %s, but never said %s\n' "$name" "$status" "$match"
    printf '%s\n' "$out" | sed 's/^/       /'
    fails=$((fails + 1))
    return
  fi
  if [ -n "$absent" ] && printf '%s' "$out" | grep -qF -- "$absent"; then
    printf '  FAIL %s -> exit %s, but said %s\n' "$name" "$status" "$absent"
    printf '%s\n' "$out" | sed 's/^/       /'
    fails=$((fails + 1))
    return
  fi
  printf '  ok   %s\n' "$name"
}

skill() {
  printf -- '---\nname: thing\nmetadata:\n  version: "%s"\n---\n\n%s\n' "$1" "$2" \
    > "$WORK/skills/thing/SKILL.md"
}

GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null git init -q --bare -b main "$ORIGIN"
mkdir -p "$WORK"
fgit init -q -b main .
fgit config user.email bench@example.invalid
fgit config user.name bench
fgit remote add origin "$ORIGIN"

echo 'a repository' > "$WORK/README.md"
mkdir -p "$WORK/skills/thing"
skill 1.0.0 'body'
fgit add .
fgit commit -qm 'add the package'

skill 1.1.0 'body, edited'
fgit commit -qam 'move the package to 1.1.0'
THING="$(fgit rev-parse HEAD)"

# A second package lands after the first, so the trunk tip is not the first package's
# newest commit. It is a plugin, so both manifest shapes are read.
mkdir -p "$WORK/plugins/other/.claude-plugin"
printf '{"name": "other", "version": "2.0.0"}\n' > "$WORK/plugins/other/.claude-plugin/plugin.json"
fgit add .
fgit commit -qm 'add a second package'
OTHER="$(fgit rev-parse HEAD)"
fgit push -q origin main

# A bump that never reached origin, so a read of the clone instead of the trunk shows.
skill 9.9.9 'body, unpushed'
fgit commit -qam 'move the package locally only'

GOOD='thing 1.1.0\n\n> 🤖 Written by AI --- read/modified by human! 🤓\n\nWhat shipped.\n'

echo 'must pass:'
clear_tags
sweep CLOSED thing
expect 0 'the newest trunk commit touching the package, read at the trunk' "$THING" '9.9.9' -- thing 7
expect 0 'the tag name built from the trunk version' 'thing_1.1.0' -- thing 7
sweep CLOSED other
expect 0 'a plugin package at its own newest commit' "other at $OTHER" -- other 7
expect 0 'a plugin package read from its plugin.json' 'tag other_2.0.0' -- other 7
sweep CLOSED thing
annotated thing_1.1.0 "$THING" "$GOOD"
expect 0 'an annotated tag on the commit, opening with name, version and disclaimer' 'clean' -- thing 7 --tag thing_1.1.0

echo 'must refuse:'
clear_tags
sweep OPEN thing
expect 1 'a sweep issue still open' 'is open' -- thing 7
sweep CLOSED thing NOT_PLANNED
expect 1 'a sweep issue closed as not planned' 'closed as not_planned' -- thing 7
sweep CLOSED repo
expect 1 'a sweep issue without the package label' 'does not carry the thing label' -- thing 7
sweep CLOSED thing
fgit tag thing_1.1.0 "$THING"
expect 1 'a tag name that exists locally' 'already exists locally' -- thing 7
clear_tags
ogit tag thing_1.1.0 "$THING"
expect 1 'a tag name that exists on origin only' 'already exists on origin' -- thing 7
expect 1 'with --tag, a tag that exists on origin' 'already exists on origin' -- thing 7 --tag thing_1.1.0
clear_tags
expect 1 'with --tag, a tag not yet cut' 'does not exist locally' -- thing 7 --tag thing_1.1.0
fgit tag thing_1.1.0 "$THING"
expect 1 'a lightweight tag' 'lightweight' -- thing 7 --tag thing_1.1.0
clear_tags
annotated thing_1.1.0 "$OTHER" "$GOOD"
expect 1 'a tag on another commit' "sits on $OTHER" -- thing 7 --tag thing_1.1.0
clear_tags
annotated thing_1.0.0 "$THING" 'thing 1.0.0\n\n> 🤖 x\n'
expect 1 'a tag named for another version' 'is not thing_1.1.0' -- thing 7 --tag thing_1.0.0
clear_tags
annotated thing_1.1.0 "$THING" 'thing 1.1.0 release\n\n> 🤖 x\n'
expect 1 'a subject that only starts with name and version' 'not "thing 1.1.0"' -- thing 7 --tag thing_1.1.0
clear_tags
annotated thing_1.1.0 "$THING" 'thing 1.1.0\n\nWhat shipped.\n'
expect 1 'a message without the disclaimer beneath the subject' 'does not open with > 🤖' -- thing 7 --tag thing_1.1.0

echo 'must not run:'
clear_tags
expect 2 'a name that is no package' 'no package named nothing' -- nothing 7
rm -f "$ISSUE"
expect 2 'gh failing to read the sweep issue' 'gh issue view' -- thing 7

printf '\n%s failure(s)\n' "$fails"
[ "$fails" = 0 ]
