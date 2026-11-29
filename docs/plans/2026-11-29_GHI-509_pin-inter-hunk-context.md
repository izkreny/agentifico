> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Pin the inter-hunk context in release's diffs

Issue #509 holds the acceptance criteria. This plan says how.

## Approach

**Both calls take `--inter-hunk-context=0` beside their `--unified`** (AC1). `diff_lines` then shows the hunks GitHub's diff shows, which is what `--pr-diff` already does in `plugins/gh-solo/skills/pr-flow/workflows/review.md`. `range_diff` then keeps two separate changes as two hunks, so `shift_line` never reads the unchanged lines between them as rewritten. No other flag is added: neither function reads a header, so the prefixes `--pr-diff` pins do not matter here.

**`build`'s `--pr-diff` help names the whole command's flags** (AC2): `--unified=3 --inter-hunk-context=0 --src-prefix=a/ --dst-prefix=b/`, as both `build` blocks in `plugins/gh-solo/skills/pr-flow/workflows/review.md` write it.

**Each call gets one bench case, in a fixture repository whose local config sets `diff.interHunkContext=10`** (AC3). `release` runs with the user's own git config, so a local setting reaches both calls. For `diff_lines`, the pull request changes lines 30 and 45, and a held finding sits at line 38, between the two hunks; the fused hunk shows it, so the unpinned call threads it where GitHub would refuse, and the pinned one refuses it as outside the diff. For `range_diff`, the fixes replace line 5 with three lines and change line 15, and a held finding sits at line 10; the fused hunk reads it as rewritten and leaves it at 10, while the pinned call moves it to 12 and does not call it rewritten.

The commits are marked `fix`. The version moves from 6.0.9 to 6.0.10, by the patch, since #509 is a child of epic #240 (AC4).

## Steps

- ::S1:: Add a `diff.interHunkContext` option to `git_fixture` in `plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh`, and the two cases: a held line between two pull-request hunks refuses as outside the diff, and a held line between two fix hunks moves to 12 without being called rewritten
- ::S2:: Pass `--inter-hunk-context=0` in `range_diff` and `diff_lines` in `plugins/gh-solo/skills/pr-flow/scripts/post-review.py`, and name the flags in `build`'s `--pr-diff` help
- ::S3:: Move the version in `plugins/gh-solo/.claude-plugin/plugin.json` to 6.0.10

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-11-29_GHI-509_pin-inter-hunk-context.md`
- ::V2:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh` passes, and both new cases were watched failing on the pre-fix `plugins/gh-solo/skills/pr-flow/scripts/post-review.py` first
- ::V3:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md $(git diff --name-only origin/main...HEAD -- docs/plans) --plans docs/plans` exits zero
- ::V4:: `python3 scripts/version-check.py`
- ::V5:: `python3 scripts/manifest-check.py`

The bench sets the option in the fixture's local config, so no gate sees a global or system setting. Other diff settings, such as `diff.algorithm`, can still split hunks differently from GitHub, and no gate here covers them. `plugins/gh-solo` is off the agents-guru list on this stack, so that check is not a gate here.

## Open questions

None.

## Settled

None yet.
