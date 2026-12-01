> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Keep findings off the plan file

Issue #387 holds the acceptance criteria. This plan says how.

## Approach

**`build` takes the plan file's path as a required `--plan-file`** (N2). The round reads it from the link under `## Plan overview`, which points at `../blob/main/<path>`, so the path is the `<path>` part of it. An exact match against each finding's `path`, with no directory or glob, so a repository keeping its plans elsewhere needs nothing more. `build` refuses a `--plan-file` the pull request's diff does not show, because a wrong path would pass every plan finding through unseen. The refusal costs a rerun of `build`, not a reviewer pass, since the findings file is still good.

**A plan-file finding leaves before every anchor rule and gets no `RF` id.** The plan is an added file, so today a `LEFT` finding on it, or one off its hunks, refuses the whole round; and on a re-review a fix commit that touches the plan would hold it. Dropping it first means neither happens. With no id, nothing downstream owes it a thread, a fix plan or a verdict: `unthreaded` reads the held ledger only, and `highest-id` never sees one.

**The record Review names each dropped finding with what it said** (N3), under `## Not posted: on the plan file`, as one line per finding: severity, axis, `path:line`, the finding and its failure scenario. Each line opens with `- ` and its text has its whitespace collapsed, so a finding whose text opens a line with `RF7 ` cannot read as a legacy id to `highest-id`. The summary line counts the dropped findings, and `No findings.` is printed only when nothing was dropped either.

**The reviewer's prose bars it on both passes** (AC1, AC2). In `plugins/gh-solo/skills/reviewer/workflows/full.md`, item 4 widens from a plan-versus-code finding to any finding anchored in the plan file, on either axis, for the reason it already gives: its only remedy is barred. A problem the plan's text points at elsewhere, such as the pull request body, goes in the report instead. `plugins/gh-solo/skills/reviewer/workflows/rescope.md` bars a new defect in the plan file, pointing at that reason rather than restating it, and names the plan by its filename shape, since that pass reads neither the body nor the plan and its spawn carries addresses only.

The issue's N2 names an open.md workflow; the file that lets a repository keep its plans elsewhere is `plugins/gh-solo/skills/pr-flow/workflows/plan.md`. The commits are marked `fix`, since the new argument is one the round passes rather than an installer. The version moves from 6.0.8 to 6.0.9, by the patch, since #387 is a child of epic #240 (AC5).

## Steps

- ::S1:: Add the cases to `plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh`, with `run_build` passing a `--plan-file` that `PR_DIFF` shows: a full pass with a plan-file finding beside an ordinary one threads only the ordinary one as `RF1` and names the plan finding's text in the record; a `LEFT` plan-file finding and one off its hunks build rather than refuse; a re-review whose unpushed diff touches the plan drops its finding rather than holding it; a dropped finding whose text opens a line with `RF7 ` leaves `highest-id` at the threaded id; a build missing `--plan-file`, and one naming a path the diff does not show, are refused
- ::S2:: In `plugins/gh-solo/skills/pr-flow/scripts/post-review.py`, add `--plan-file`, refuse it when the diff does not show it, drop plan-file findings before the side and hunk checks and before id assignment, and render them in the record Review and the printed summary
- ::S3:: Pass `--plan-file` in both `build` blocks of `plugins/gh-solo/skills/pr-flow/workflows/review.md`, say where the path comes from, and say that a dropped finding gets no fix plan and is named in the round report; correct the claim in `plugins/gh-solo/skills/pr-flow/references/review-protocol.md` that every finding of every round ends as a thread
- ::S4:: Widen item 4 of `plugins/gh-solo/skills/reviewer/workflows/full.md` and add the bar to question 2 of `plugins/gh-solo/skills/reviewer/workflows/rescope.md`
- ::S5:: Move the version in `plugins/gh-solo/.claude-plugin/plugin.json` to 6.0.9

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-11-28_GHI-387_keep-findings-off-the-plan-file.md`
- ::V2:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh` passes. The pre-fix `plugins/gh-solo/skills/pr-flow/scripts/post-review.py` fails every case on the unknown argument, which is red for the wrong reason, so each new case is watched failing on a mutation instead: the drop removed with `--plan-file` still accepted, and, for the refusal, the shown-path check removed
- ::V3:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md $(git diff --name-only origin/main...HEAD -- docs/plans) --plans docs/plans` exits zero
- ::V4:: `python3 scripts/version-check.py`
- ::V5:: `python3 scripts/manifest-check.py`

The bench feeds `build` a findings file, so no gate sees whether a real reviewer still returns a plan finding after the prose change. A round runs the installed plugin, not this branch, so the fix reaches a round only after a release ships it. `plugins/gh-solo` is off the agents-guru list on this stack, so that check is not a gate here.

## Open questions

None.

## Settled

None yet.
