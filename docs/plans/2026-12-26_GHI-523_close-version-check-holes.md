> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Close version-check's quoted, moved and stale-base holes

Issue [#523](https://github.com/izkreny/agentifico/issues/523), a child of epic #316.

## Where this branch sits

**It is cut from the tip of `fix/GHI-522_manifest-bench-fixture`, and its pull request's base is that branch.** #523 is blocked by #522, and the issue's own `## Dependencies` says that records the stack's order. That is the exception *An epic child's blocker is its stack parent, not a wait* in `.agents/gh-solo.md` names.

**The change is repository-level.** It touches `scripts/version-check.py`, its bench and this plan, so no package's version moves.

## Reading the diff

**The script reads `git diff -z --name-status -M` in place of `git diff --name-only`.** With `-z` git quotes no name, which closes the first hole. With `-M` a rename carries its old path and its new one, which the second hole needs.

**Both paths of a rename count as touched.** A file moved out of a package changes that package, so the package it left owes a bump too. The current command prints only the new path.

## What counts as a moved package

A package at the head is compared with an old package when each of these holds:

- it has no manifest of its own at the base;
- git pairs at least one of its files with a file of the old package;
- the old package has no file left at the head.

**The last condition tells a move from a donation.** A file moved out of a living package into a new one leaves both standing, and the new package owes nothing to the donor's version.

**Any paired file is enough, not only the manifest.** A move that rewrites a short plugin manifest can drop it below git's similarity threshold, and pairing on the manifest alone would then pass the move in silence. Where files come from several retired packages, the one that gave the most is the old path.

**A retired package that shares a file with an unrelated new one, in one range, reads as a move.** The script cannot tell them apart. It then asks the new package for a version above the retired one, which is a refusal a reader sees rather than a pass nobody does.

## The stale base

**The guard runs when the range's base resolves to `refs/remotes/origin/<branch>`**, in the two-dot, the three-dot and the default form. It compares that ref with `git ls-remote origin refs/heads/<branch>`. When they differ it exits 2 and names both commits, and the message says to fetch. A branch the remote no longer has exits 2 as well.

**The full ref name is asked for, never the short one**, because `git ls-remote origin main` also matches a branch named `x/main`.

**A commit or a local branch as the base stays offline.** Neither claims to be what the remote holds.

## Steps

- ::S1:: Add the bench's bad cases and their good twins for AC1, AC2 and AC4, and the case AC3 names, then watch each bad case fail on the current script
- ::S2:: Read the diff with `-z --name-status -M`, counting both paths of a rename
- ::S3:: Compare a moved package with its manifest at the old path
- ::S4:: Refuse a base that lags the remote, and say in the docstring that the script reads it
- ::S5:: Run the old and the new script on every commit of `origin/main` and explain each verdict that changed

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-12-26_GHI-523_close-version-check-holes.md`
- ::V2:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md docs/plans/2026-11-28_GHI-304_check-stacked-bump-against-parent.md docs/plans/2026-11-29_GHI-317_check-tag-before-push.md docs/plans/2026-12-01_GHI-322_repo-check-gaps.md docs/plans/2026-12-08_GHI-522_manifest-bench-fixture.md docs/plans/2026-12-26_GHI-523_close-version-check-holes.md --plans docs/plans`
- ::V3:: `bash scripts/test-version-check.sh` exits 0; seen red with `scripts/version-check.py` as it is at `e1d98f0`, where every bad case S1 adds is reported as `FAIL`
- ::V4:: `bash scripts/test-release-check.sh` exits 0, since `scripts/release-check.py` loads this script's version reading
- ::V5:: `python3 scripts/version-check.py "origin/fix/GHI-522_manifest-bench-fixture...HEAD"` exits 0 after a `git fetch origin`

The benches run against a local bare repository, so no gate sees the guard ask GitHub except V5, whose base is a real `origin` ref. S5's comparison is a reading with no exit code, so its result goes on the implementation record.

## Open questions

- ::Q1:: **Should the script reach the network to refuse a stale base, where #304 settled for a stated precondition?** I recommend yes. RF1 on #304 rejected a guard on the local parent branch, because deleting, resetting or amending that branch left a false pass. This guard asks the remote, so none of those can fool it. The cost is one `git ls-remote` per run on an `origin` base, and an exit 2 when offline. The branch is built this way, as AC4 asks.

## Settled

None yet.
