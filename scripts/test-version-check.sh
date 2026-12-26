#!/usr/bin/env bash
# Regression bench for version-check.py. Run it after any edit to that file.
#
# It exists because a check that has only ever been seen to pass is indistinguishable
# from one that passes on everything. The first two cases replay real commits of this
# repository: 390f9e5 changed six gh-solo files and left the version at 3.0.0, which is
# the failure this check was written for, and 91933a2 touched repository-level files
# only, which must stay quiet. The rest are synthetic, for shapes the history has not
# produced yet.
set -euo pipefail

CHECK="$(cd "$(dirname "$0")" && pwd)/version-check.py"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
SYNTH="$(mktemp -d)"
ORIGIN="$(mktemp -d)"
trap 'rm -rf "$SYNTH" "$ORIGIN"' EXIT

fails=0

# The fixture's own git calls read no configuration but their own, so signing, hooks or
# templates set up on the machine cannot stop the bench before a case has run.
fgit() {
  GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null git -C "$SYNTH" "$@"
}

expect() {
  local want="$1" repo="$2" range="$3" name="$4" match="${5:-}"
  local out status
  set +e
  out="$(cd "$repo" && python3 "$CHECK" ${range:+"$range"} 2>&1)"
  status=$?
  set -e
  if [ "$status" != "$want" ]; then
    printf '  FAIL %s -> exit %s, wanted %s\n' "$name" "$status" "$want"
    printf '       %s\n' "$out"
    fails=$((fails + 1))
    return
  fi
  if [ -n "$match" ] && ! printf '%s' "$out" | grep -q -- "$match"; then
    printf '  FAIL %s -> exit %s, but never said %s\n' "$name" "$status" "$match"
    printf '       %s\n' "$out"
    fails=$((fails + 1))
    return
  fi
  printf '  ok   %s\n' "$name"
}

skill() {
  printf -- '---\nname: thing\nmetadata:\n  version: "%s"\n---\n\n%s\n' "$1" "$2" \
    > "$SYNTH/skills/thing/SKILL.md"
}

other() {
  printf -- '---\nname: other\nmetadata:\n  version: "%s"\n---\n\n%s\n' "$1" "$2" \
    > "$SYNTH/skills/other/SKILL.md"
}

# The synthetic repository. Each single-commit range below is one commit against its
# parent; the two-dot and three-dot cases at the end cover the other range forms, which
# are the ones a real gate run takes.
fgit init -q -b main .
fgit config user.email bench@example.invalid
fgit config user.name bench
# WHY: the check runs under the machine's own git config, where quotePath=false would
# hide the quoted-name failure this fixture exists to show.
fgit config core.quotePath true

echo 'a repository' > "$SYNTH/README.md"
fgit add .
fgit commit -qm 'the root commit, carrying no package'

mkdir -p "$SYNTH/skills/thing"
skill 1.0.0 'body'
fgit add .
fgit commit -qm 'add the package'
ADDED="$(fgit rev-parse HEAD)"

skill 1.0.0 'body, edited'
fgit commit -qam 'change it without moving the version'
STUCK="$(fgit rev-parse HEAD)"

skill 1.1.0 'body, edited again'
fgit commit -qam 'change it and move the version'
MOVED="$(fgit rev-parse HEAD)"

skill 0.9.0 'body, edited once more'
fgit commit -qam 'change it and move the version backwards'
BACKWARDS="$(fgit rev-parse HEAD)"

printf -- '---\nname: thing\n---\n\nbody, unversioned\n' > "$SYNTH/skills/thing/SKILL.md"
fgit commit -qam 'drop the version field'
UNVERSIONED="$(fgit rev-parse HEAD)"

fgit rm -q -r skills/thing
fgit commit -qm 'retire the package'
RETIRED="$(fgit rev-parse HEAD)"

mkdir -p "$SYNTH/skills"
echo 'what lives here' > "$SYNTH/skills/README.md"
fgit add .
fgit commit -qm 'add a file directly under skills'
STRAY="$(fgit rev-parse HEAD)"

mkdir -p "$SYNTH/docs/plans"
echo 'a plan' > "$SYNTH/docs/plans/plan.md"
fgit add .
fgit commit -qm 'touch repository-level files only'
REPO_ONLY="$(fgit rev-parse HEAD)"

# Two side branches off ADDED, so the three-dot form has a merge base to find.
fgit checkout -q -b side-moved "$ADDED"
skill 2.0.0 'body, on a branch'
fgit commit -qam 'change it on a branch and move the version'
SIDE_MOVED="$(fgit rev-parse HEAD)"

fgit checkout -q -b side-stuck "$ADDED"
skill 1.0.0 'body, on another branch'
fgit commit -qam 'change it on a branch without moving the version'
SIDE_STUCK="$(fgit rev-parse HEAD)"

# A two-branch stack off ADDED: the lower branch moves the version, and the upper branch
# changes the package without moving it. Against the trunk the lower bump hides the
# upper branch's miss, so the gate passes the pull request's base as the range instead.
fgit checkout -q -b stack-lower "$ADDED"
skill 1.0.1 'body, on the lower branch'
fgit commit -qam 'change it on the lower branch and move the version'

fgit checkout -q -b stack-upper
skill 1.0.1 'body, on the upper branch'
fgit commit -qam 'change it on the upper branch without moving the version'
STACK_UPPER="$(fgit rev-parse HEAD)"

fgit checkout -q main

# A second package, carrying a file beside its manifest, so the manifest can be deleted
# while the package itself survives. Both shapes below are read off it.
mkdir -p "$SYNTH/skills/other/references"
other 1.1.0 'body'
echo 'a reference' > "$SYNTH/skills/other/references/notes.md"
fgit add .
fgit commit -qm 'add a second package with a file beside its manifest'

other 1.1 'body, edited'
fgit commit -qam 'rewrite the version with one dotted part fewer'
SHORTENED="$(fgit rev-parse HEAD)"

fgit rm -q skills/other/SKILL.md
echo 'a reference, edited' > "$SYNTH/skills/other/references/notes.md"
fgit commit -qam 'delete the manifest while the rest of the package stays'
ORPHANED="$(fgit rev-parse HEAD)"

# A directory under skills/ that never carries a manifest, then scrapped wholesale. The
# survival test draws the retirement boundary here, and neither side of it is an
# acceptance criterion of #41, so nothing else would catch it moving.
mkdir -p "$SYNTH/skills/legacy"
echo 'no manifest here' > "$SYNTH/skills/legacy/notes.md"
fgit add .
fgit commit -qm 'add a directory that never carries a manifest'
UNMANIFESTED="$(fgit rev-parse HEAD)"

fgit rm -q -r skills/legacy
fgit commit -qm 'scrap that directory wholesale'
SCRAPPED="$(fgit rev-parse HEAD)"

# Files whose names git quotes: one that is not ASCII, and one that is not UTF-8 either.
fgit checkout -q -b quoted "$ADDED"
echo 'a note' > "$SYNTH/skills/thing/naïve.md"
fgit add .
fgit commit -qm 'add a file with a quoted name without moving the version'
QUOTED_STUCK="$(fgit rev-parse HEAD)"

echo 'a note, edited' > "$SYNTH/skills/thing/naïve.md"
skill 1.0.1 'body'
fgit commit -qam 'change the quoted file and move the version'
QUOTED_MOVED="$(fgit rev-parse HEAD)"

echo 'a note' > "$SYNTH/skills/thing/"$'na\351ve.md'
fgit add .
fgit commit -qm 'add a file whose name is not UTF-8 without moving the version'
UNDECODABLE="$(fgit rev-parse HEAD)"

# A package moved to a new directory. The starting point carries a reference of some
# length beside the manifest, so git can still pair the move when the manifest is
# rewritten, and a second package, so one move can take files from each.
fgit checkout -q -b moves "$ADDED"
mkdir -p "$SYNTH/skills/thing/references" "$SYNTH/skills/other/references"
seq 1 40 | sed 's/^/thing, line /' > "$SYNTH/skills/thing/references/notes.md"
seq 1 40 | sed 's/^/thing, item /' > "$SYNTH/skills/thing/references/list.md"
seq 1 40 | sed 's/^/other, line /' > "$SYNTH/skills/other/references/other.md"
skill 1.0.1 'body'
other 5.0.0 'body'
fgit add .
fgit commit -qm 'give the package references and add a second package'
BEFORE_MOVE="$(fgit rev-parse HEAD)"

fgit mv skills/thing skills/renamed
fgit commit -qm 'move the package without moving its version'
RENAMED_STUCK="$(fgit rev-parse HEAD)"

fgit checkout -q -b moves-bumped "$BEFORE_MOVE"
skill 1.0.2 'body'
fgit mv skills/thing skills/renamed
fgit commit -qam 'move the package and its version'
RENAMED_MOVED="$(fgit rev-parse HEAD)"

fgit checkout -q -b moves-rewritten "$BEFORE_MOVE"
skill 1.0.1 "$(seq 1 60 | sed 's/^/rewritten /')"
fgit mv skills/thing skills/renamed
fgit commit -qam 'move the package, rewriting its manifest but not its version'
RENAMED_REWRITTEN="$(fgit rev-parse HEAD)"

fgit checkout -q -b moves-kind "$BEFORE_MOVE"
mkdir -p "$SYNTH/plugins/thing/.claude-plugin" "$SYNTH/plugins/thing/skills"
fgit mv skills/thing plugins/thing/skills/thing
printf '{"name": "thing", "version": "1.0.1"}\n' > "$SYNTH/plugins/thing/.claude-plugin/plugin.json"
fgit add .
fgit commit -qm 'move the skill into a plugin without moving its version'
SKILL_TO_PLUGIN="$(fgit rev-parse HEAD)"

# A fold where git cannot pair the rewritten manifest, so the file count decides.
fgit checkout -q -b moves-merged "$BEFORE_MOVE"
skill 1.0.2 "$(seq 1 60 | sed 's/^/rewritten /')"
fgit mv skills/thing skills/renamed
fgit mv skills/other/references/other.md skills/renamed/references/other.md
fgit rm -q -r skills/other
fgit commit -qam 'move the package and its version, and fold the second one into it'
MERGED="$(fgit rev-parse HEAD)"

# The same fold with the second package giving most of the files, so only the paired
# manifest says which package moved.
fgit checkout -q -b outnumbered "$BEFORE_MOVE"
for part in 1 2 3 4; do
  seq 1 40 | sed "s/^/other, part $part, line /" > "$SYNTH/skills/other/references/part$part.md"
done
other 0.5.0 'body'
fgit add .
fgit commit -qm 'give the second package more files and a lower version than the first'
fgit mv skills/thing skills/renamed
for part in 1 2 3 4; do
  fgit mv "skills/other/references/part$part.md" "skills/renamed/references/part$part.md"
done
fgit rm -q -r skills/other
fgit commit -qm 'fold the larger package into the moved one without moving its version'
OUTNUMBERED_STUCK="$(fgit rev-parse HEAD)"

fgit checkout -q -b outnumbered-moved "$OUTNUMBERED_STUCK~"
other 5.0.0 'body'
fgit commit -qam 'give the second package a higher version than the first'
skill 1.0.2 'body'
fgit mv skills/thing skills/renamed
for part in 1 2 3 4; do
  fgit mv "skills/other/references/part$part.md" "skills/renamed/references/part$part.md"
done
fgit rm -q -r skills/other
fgit commit -qam 'fold the larger package into the moved one and move its version'
OUTNUMBERED_MOVED="$(fgit rev-parse HEAD)"

fgit checkout -q -b donation "$BEFORE_MOVE"
mkdir -p "$SYNTH/skills/fresh"
printf -- '---\nname: fresh\nmetadata:\n  version: "0.1.0"\n---\n\nnew\n' > "$SYNTH/skills/fresh/SKILL.md"
fgit mv skills/thing/references/notes.md skills/fresh/notes.md
fgit add .
fgit commit -qm 'give a file to a new package without moving the version of the one it left'
DONATED_STUCK="$(fgit rev-parse HEAD)"

skill 1.0.2 'body'
fgit commit -qam 'move the version of the package the file left'
DONATED_MOVED="$(fgit rev-parse HEAD)"

# The remote. Its main and trunk both hold the lower stack branch, whose bump satisfies
# the upper one, and only origin/main lags behind them. a/main is what a query for the
# short name main would match too, and origin/gone is a branch the remote has dropped.
GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null git init -q --bare "$ORIGIN"
fgit remote add origin "$ORIGIN"
fgit push -q origin stack-lower:refs/heads/main stack-lower:refs/heads/trunk "$ADDED:refs/heads/a/main"
LOWER="$(fgit rev-parse stack-lower)"
fgit update-ref refs/remotes/origin/main "$ADDED"
fgit update-ref refs/remotes/origin/gone "$ADDED"
fgit checkout -q stack-upper

echo 'must refuse:'
expect 1 "$HERE" 390f9e5 'the real commit that broke the rule' 'plugins/gh-solo'
expect 1 "$SYNTH" "$STUCK" 'a skill changed with its version standing still' 'stayed at 1.0.0'
expect 1 "$SYNTH" "$BACKWARDS" 'a version moved backwards' 'went back from 1.1.0 to 0.9.0'
expect 1 "$SYNTH" "$UNVERSIONED" 'a changed skill declaring no version' 'declares no metadata.version'
expect 1 "$SYNTH" "$ADDED..$STUCK" 'the two-dot form over a standing-still version' 'stayed at 1.0.0'
expect 1 "$SYNTH" "main...$SIDE_STUCK" 'the three-dot form over a standing-still version' 'stayed at 1.0.0'
expect 1 "$SYNTH" "$SHORTENED" 'a version rewritten with one dotted part fewer' 'stayed at 1.1 ('
expect 1 "$SYNTH" "$ORPHANED" 'a manifest deleted while its package survives' 'carries no skills/other/SKILL.md'
expect 1 "$SYNTH" "$UNMANIFESTED" 'a live directory that carries no manifest' 'carries no skills/legacy/SKILL.md'
expect 1 "$SYNTH" "stack-lower...$STACK_UPPER" 'an upper stack branch against its parent, the version standing still' 'stayed at 1.0.1'
expect 1 "$SYNTH" "$QUOTED_STUCK" 'a file with a quoted name, the version standing still' 'skills/thing: .*stayed at 1.0.0'
expect 1 "$SYNTH" "$UNDECODABLE" 'a file whose name is not UTF-8, the version standing still' 'skills/thing: .*stayed at 1.0.1'
expect 1 "$SYNTH" "$RENAMED_STUCK" 'a package moved with its version standing still' 'skills/renamed: moved from skills/thing.*stayed at 1.0.1'
expect 1 "$SYNTH" "$RENAMED_REWRITTEN" 'a package moved with its manifest rewritten, the version standing still' 'skills/renamed: moved from skills/thing.*stayed at 1.0.1'
expect 1 "$SYNTH" "$OUTNUMBERED_STUCK" 'a package moved with its version standing still, most files coming from a second at a lower version' 'skills/renamed: moved from skills/thing.*stayed at 1.0.1'
expect 1 "$SYNTH" "$SKILL_TO_PLUGIN" 'a skill moved into a plugin with its version standing still' 'plugins/thing: moved from skills/thing.*stayed at 1.0.1'
expect 1 "$SYNTH" "$DONATED_STUCK" 'a file moved out of a package whose version stands still' 'skills/thing: .*stayed at 1.0.1'
expect 1 "$SYNTH" "origin/trunk...stack-upper" 'a current origin base, the version standing still' 'stayed at 1.0.1'

echo 'must not run:'
expect 2 "$SYNTH" "origin/main...stack-upper" 'the three-dot form on an origin base behind the remote' "$ADDED.*$LOWER"
expect 2 "$SYNTH" "origin/main..stack-upper" 'the two-dot form on an origin base behind the remote' "$ADDED.*$LOWER"
expect 2 "$SYNTH" "" 'the default range on an origin base behind the remote' "$ADDED.*$LOWER"
expect 2 "$SYNTH" "origin/gone...stack-upper" 'an origin base whose branch the remote no longer has' 'no branch gone'

echo 'must stay quiet:'
expect 0 "$HERE" 91933a2 'a real commit touching no package'
expect 0 "$SYNTH" "$ADDED" 'a package added on the branch'
expect 0 "$SYNTH" "$MOVED" 'a skill changed with its version moved'
expect 0 "$SYNTH" "$RETIRED" 'a package retired'
expect 0 "$SYNTH" "$SCRAPPED" 'a directory that never carried a manifest, scrapped'
expect 0 "$SYNTH" "$STRAY" 'a file directly under skills, owned by no package'
expect 0 "$SYNTH" "$REPO_ONLY" 'repository-level files only'
expect 0 "$SYNTH" "$ADDED..$MOVED" 'the two-dot form over a moved version'
expect 0 "$SYNTH" "main...$SIDE_MOVED" 'the three-dot form over a moved version'
expect 0 "$SYNTH" "main...$STACK_UPPER" 'an upper stack branch against the trunk, which the lower bump satisfies'
expect 0 "$SYNTH" "$QUOTED_MOVED" 'a file with a quoted name, the version moved'
expect 0 "$SYNTH" "$RENAMED_MOVED" 'a package moved with its version moved'
expect 0 "$SYNTH" "$MERGED" 'a package moved with its version and its manifest rewritten, taking one file from a second at a higher version'
expect 0 "$SYNTH" "$OUTNUMBERED_MOVED" 'a package moved with its version, most files coming from a second at a higher version'
expect 0 "$SYNTH" "$DONATED_STUCK..$DONATED_MOVED" 'the version moved after a file left the package'
expect 0 "$SYNTH" "$BEFORE_MOVE..$DONATED_MOVED" 'a new package holding a file from one that is still there'
expect 0 "$SYNTH/skills" "$BEFORE_MOVE..$DONATED_MOVED" 'the same new package, checked from a subdirectory'
expect 0 "$SYNTH" "origin/trunk...$SIDE_MOVED" 'a current origin base, the version moved'

fgit fetch -q origin
expect 0 "$SYNTH" "origin/main...$SIDE_MOVED" 'the lagging origin base after a fetch, the version moved'

printf '\n%s failure(s)\n' "$fails"
[ "$fails" = 0 ]
