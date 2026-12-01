> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Answer which probable repo-check gaps are real

Issue [#322](https://github.com/izkreny/agentifico/issues/322), a spike and a child of epic #316.

## Where this branch sits

**It is cut from the tip of `feat/GHI-317_check-tag-before-push`, and its pull request's base is that branch.** #322 is blocked by #317, and the issue's own `## Dependencies` says that records the stack's order, so the issues this spike opens land above it. That is the exception *An epic child's blocker is its stack parent, not a wait* in `.agents/gh-solo.md` names, so the blocker does not stop the branch.

**Every gap is settled against this branch's tree, never the trunk's.** The tree already holds #304's base-range version check and #317's release check, so a gap they closed is judged closed here.

## What this branch carries

This plan and nothing else. The deliverables are a comment on #322 and one issue per scriptable gap under #316. The issue rules out a check as a deliverable, so every probe runs in a scratch clone outside the worktree, and nothing it writes is committed.

## How a gap gets its verdict

**A gap is real only when its failure is seen.** Each one is reproduced in a scratch clone: the input that should fail, the command, and what the command did instead. A gap whose failure cannot be produced on this tree is not real, and its row names the run that showed it.

**A real gap is scriptable only when a throwaway prototype decides it.** The prototype must pass a good case and fail the bad one with no reading of prose. Where deciding needs a reading, such as whether a criterion turns on another child's merge, the gap is real but a judgement.

**A scriptable gap names its home.** Its row names the existing script it extends or the new one it needs, and the issue that carries it says so.

## The gaps, and how each is probed

- **Gap 1, the epic shape.** Read every open and closed epic's children for a criterion naming a `<name>_<version>` tag or another child's merge. Then try a pattern that finds the tag, and test whether any pattern finds the merge clause without a reading.
- **Gap 2, the checks a diff owes.** Map each "after any edit to" clause under *Check commands* in `.agents/gh-solo.md` to its command. Then compare the merged plans' `## Verification` against their branches' changed paths, to see if a branch has missed a bench.
- **Gap 3, the version-part floor.** Compare the `!`, `BREAKING CHANGE:` and `feat` marks on each merged package range against the part that moved. Read it against the stacked-patch rule in `AGENTS.md`, and against #304.
- **Gap 4, the shallow clone.** Run `scripts/test-manifest-check.sh` in a `git clone --depth 1` of this branch.
- **Gap 5, version-check's edges.** In a scratch clone, run `scripts/version-check.py` on a change to a path git quotes, on a package moved between directories without a bump, and with `origin/main` left behind the trunk.

## Staged for the owner

Everything posted under the owner's name is drafted first and posted on their word:

- the verdict comment on #322;
- one issue body per scriptable gap, each a child of #316 and blocked by #322.

## Steps

- ::S1:: Probe gap 1 and record its verdict and evidence
- ::S2:: Probe gap 2 and record its verdict and evidence
- ::S3:: Probe gap 3 and record its verdict and evidence
- ::S4:: Probe gap 4 in a shallow clone and record its verdict and evidence
- ::S5:: Probe gap 5's three edges in a scratch clone and record each verdict and its evidence
- ::S6:: Stage the verdict comment and one issue body per scriptable gap as drafts for the owner

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-12-01_GHI-322_repo-check-gaps.md`
- ::V2:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md docs/plans/2026-11-28_GHI-304_check-stacked-bump-against-parent.md docs/plans/2026-11-29_GHI-317_check-tag-before-push.md docs/plans/2026-12-01_GHI-322_repo-check-gaps.md --plans docs/plans`
- ::V3:: `python3 scripts/version-check.py "origin/feat/GHI-317_check-tag-before-push...HEAD"` exits 0 after a `git fetch origin`
- ::V4:: `git diff --quiet origin/feat/GHI-317_check-tag-before-push...HEAD -- . ':!docs/plans'` exits 0, so the branch carries no probe

No gate can tell whether a verdict is right. The owner judges each row on the comment, against the evidence it names.

## Open questions

None.

## Settled

None yet.
