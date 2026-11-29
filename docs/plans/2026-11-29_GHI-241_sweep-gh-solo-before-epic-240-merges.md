> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Sweep gh-solo before epic #240 merges

Issue #241 holds the acceptance criteria, as the last child of epic #240. This plan says how.

## The stack

Its `blockedBy` names #509, #387 and #313, all open. This is the stacked exception in *An epic child's blocker is its stack parent, not a wait* in `.agents/gh-solo.md`. The branch is cut from `fix/GHI-509_pin-inter-hunk-context` at `c6e8c5b`, and that branch is the pull request's base. #387 and #313 sit below #509 in the same stack, so their work is already in this tree. Every other child of #240 sits in this branch's ancestry, checked branch by branch against `origin`. The trunk sitting ahead of this branch is normal for a stack, so nothing fast-forwards.

## The standard

The trunk is four commits ahead of the stack, and none touches `skills/agents-guru` or `plugins/gh-solo`. So the sweep holds the plugin to the rules in this tree. One of them edits the gate list in `.agents/gh-solo.md`, which S6 also edits, so the stack's next sync may conflict there.

## The sweep

One reviewer subagent reads the whole of `plugins/gh-solo` inline, as one document, following `skills/agents-guru/workflows/review.md` from this tree by path. The run covers every skill and the files that belong to no skill: the manifest, the agents, the hooks and the README. The prompt is the invocation in the issue's N1. The reviewer reports and edits nothing. Its id is kept, so its Step 5 can judge the fixes.

The record goes on #241 in two comments, per *The skill review is its own issue, not a branch's gate* in `.agents/gh-solo.md`: the findings comment, one row per `AGF{n}`, then the verdicts comment once Step 5 has run. Each fix commit cites its id. A fix outside the package, in `AGENTS.md` or `.agents/gh-solo.md`, lands here as the sweep's standing exception.

Two things get a direct read beside the reviewer's. The first is N3: `plugins/gh-solo/agents/reviewer.md` against *Never write* in the reviewer skill. The second is that the README still describes the plugin as it now is.

## The gate list

`node skills/agents-guru/scripts/check.js plugins/gh-solo` exits 1 at `c6e8c5b`, with seven errors:

- `plugins/gh-solo/skills/pr-flow/scripts/settings-check.py:4`, `Counts`, which is N4's own entry.
- `plugins/gh-solo/skills/pr-flow/scripts/post-review.py:173`, `History`, and `:1102` and `:1105`, `Position`. N4 named `:164` and `:549` in this file, and the stack has since grown it.
- `plugins/gh-solo/skills/pr-flow/workflows/review.md:252`, `Position`.
- `plugins/gh-solo/skills/reviewer/workflows/full.md:24` and `:26`, `Counts`.

Each is a finding of this sweep. Once the check exits zero, `plugins/gh-solo` moves from *Packages off the list* back onto the list in `.agents/gh-solo.md`.

## The version

No commit or pull request title in the stack carries `!`, a `BREAKING CHANGE:` trailer or a `feat`. So the release is a patch measured from the trunk's 6.0.1, and `version` in `plugins/gh-solo/.claude-plugin/plugin.json` moves from 6.0.10 to 6.0.2 in its own commit, once the fixes are in. A fix that adds behaviour or breaks an interface would move that part instead.

## Steps

- ::S1:: Run the reviewer over `plugins/gh-solo`, and keep its id.
- ::S2:: Post the findings comment on #241.
- ::S3:: Read `plugins/gh-solo/agents/reviewer.md` against the reviewer skill's *Never write*, and the README against the plugin, and add what turns up as findings.
- ::S4:: Fix each finding, citing its id in the commit, or have the resumed reviewer refute it per Step 5.
- ::S5:: Watch each new or changed check fail before trusting it.
- ::S6:: Put `plugins/gh-solo` back on the agents-guru gate list in `.agents/gh-solo.md`.
- ::S7:: Move `version` in `plugins/gh-solo/.claude-plugin/plugin.json` to 6.0.2.
- ::S8:: Resume the reviewer on the fix commits for a verdict per id, and post the verdicts comment on #241.

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-11-29_GHI-241_sweep-gh-solo-before-epic-240-merges.md`
- ::V2:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md $(git diff --name-only origin/main...HEAD -- docs/plans) --plans docs/plans`
- ::V3:: `python3 scripts/version-check.py`
- ::V4:: `python3 scripts/manifest-check.py`
- ::V5:: `node skills/agents-guru/scripts/check.js plugins/gh-solo`, seen failing at `c6e8c5b`
- ::V6:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-docs-check.sh`
- ::V7:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-plan-check.sh`
- ::V8:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh`
- ::V9:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-watch.sh`
- ::V10:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-read-config.sh`
- ::V11:: `bash plugins/gh-solo/skills/setup/scripts/test-setup.sh`
- ::V12:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-settings-check.sh`
- ::V13:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-criteria-check.sh`
- ::V14:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-keys-check.sh`
- ::V15:: `bash plugins/gh-solo/hooks/test-ask-before-trunk-push.sh`
- ::V16:: `node skills/agents-guru/scripts/check.js AGENTS.md .agents/gh-solo.md .agents/dependencies.md`

V1 names this plan alone, since the repository's substitution would also hand it the plans below this branch. The version check's range takes in the bumps below this branch, so only S7 holds this branch's bump. Every plugin bench is listed, since which files the fixes touch is not known yet. V16 is owed because S6 edits `.agents/gh-solo.md`. Most fixes are prose, which no gate reads for meaning: the resumed reviewer's verdicts judge those.

## After the review round

The Vale re-mine is the last task, run after the round's fixes are pushed and before the merge, per *How a phrase list grows* in `skills/agents-guru/references/maintaining.md`. It reads everything merged since `gh-solo_6.0.0`, skipping what an earlier re-mine record already covers, plus every other pull request in the epic's stack, this issue's findings, this pull request's threads and this branch's commits. Every new token goes on an `agents-guru` issue opened from this one, and none lands on this branch. The issue records what was read and what was skipped.

## Open questions

None.

## Settled

None yet.
