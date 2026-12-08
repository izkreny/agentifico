> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Carry the manifest bench's fixture in the bench

Issue [#522](https://github.com/izkreny/agentifico/issues/522), a child of epic #316.

## Where this branch sits

**It is cut from the tip of `docs/GHI-322_repo-check-gaps`, and its pull request's base is that branch.** #522 is blocked by #322, and the issue's own `## Dependencies` says that records the stack's order. That is the exception *An epic child's blocker is its stack parent, not a wait* in `.agents/gh-solo.md` names.

**The change is repository-level.** It touches `scripts/test-manifest-check.sh` and this plan, so no package's version moves.

## The change

**Case 1 stops reading `c065668` with git and writes the two files itself.** `c065668` is on no branch and no tag, so no clone has it, and the bench exits 128 before it reports a case. Both clones of `docs/GHI-322_repo-check-gaps` were seen failing that way, a full one and a `--depth 1` one, each cloned from the remote.

**The two files go inline, verbatim, each in a quoted heredoc.** Verbatim keeps the case a replay of the real tree, so nobody has to argue that a cut kept the drift. Inline keeps the bench one file, so no fixture path needs a home or a line in `.agents/gh-solo.md`.

**The case keeps its exit 1 and its name**, and the bench's header comment says why the files are carried rather than read.

## Steps

- ::S1:: Replace case 1's two repository reads with the two files at `c065668`, verbatim, in quoted heredocs
- ::S2:: Say in the bench's header comment that the files are carried because no clone has `c065668`
- ::S3:: Watch case 1 fail with `gh-cli` removed from the fixture's keywords, then restore it
- ::S4:: Push, then run the bench in a full and a `--depth 1` clone of this branch from the remote

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-12-08_GHI-522_manifest-bench-fixture.md`
- ::V2:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md docs/plans/2026-11-28_GHI-304_check-stacked-bump-against-parent.md docs/plans/2026-11-29_GHI-317_check-tag-before-push.md docs/plans/2026-12-01_GHI-322_repo-check-gaps.md docs/plans/2026-12-08_GHI-522_manifest-bench-fixture.md --plans docs/plans`
- ::V3:: `bash scripts/test-manifest-check.sh` exits 0 in the worktree
- ::V4:: `bash scripts/test-manifest-check.sh` exits 0 in a full and a `--depth 1` clone of this branch's pushed tip from the remote; seen red on the same two clones of `docs/GHI-322_repo-check-gaps`, which exit 128 on `fatal: invalid object name 'c065668'`
- ::V5:: `bash scripts/test-manifest-check.sh` exits 1 and reports `FAIL c065668` with `"gh-cli"` removed from the fixture's keywords, which is the case's seen-red run
- ::V6:: `git grep -qF 'show c065668' -- scripts/test-manifest-check.sh` exits 1; seen red on the pre-fix file, where it exits 0
- ::V7:: `python3 scripts/version-check.py "origin/docs/GHI-322_repo-check-gaps...HEAD"` exits 0 after a `git fetch origin`

A clone made from a local path shares this repository's objects, `c065668` among them, so V4's clones come from the remote URL.

## Open questions

None.

## Settled

None yet.
