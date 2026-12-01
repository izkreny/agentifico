> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Hold findings on paths git quotes

Issue #313 holds the acceptance criteria. This plan says how.

## Approach

**The script unquotes, and the caller's `git diff` stays as it is** (N1). `core.quotePath=false` would not stop git quoting a name that holds `"`, `\`, a tab or a newline, so the decode is needed either way.

**Each side of the `diff --git` line is read as either a quoted string or a bare prefixed path.** Git quotes each side on its own, so a rename between a plain and a non-ASCII name writes `diff --git a/plain.md "b/\305\276.md"`, one side of each kind. A quoted side runs to its closing unescaped `"`, which keeps `\"` inside the name. A bare side keeps today's greedy match, so an unquoted header is split exactly as it is today (AC3).

**The decode is the one `header_path` already does.** It moves into an `unquote` helper that `header_path` and `unpushed_paths` both call, so the two readers of one diff format cannot decode it two ways. `unpushed_paths` unquotes the `---`/`+++` name after its trailing tab is stripped and before `/dev/null` and the prefix are tested.

**The bench cases are taken from git's own output.** The headers were reproduced in a scratch repository: both sides quoted, a mixed rename each way, and a name holding `"` and a space, whose `---`/`+++` lines end in a tab.

The commits are marked `fix`, since no interface an installer calls changes. The version moves from 6.0.7 to 6.0.8, by the patch, since #313 is a child of epic #240 (AC4).

## Steps

- ::S1:: Add the held-or-not cases to `plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh` and watch them fail, each with a `--pr-diff` that shows its anchor so an unheld finding builds with `0 held` rather than refusing: a full quoted header on a non-ASCII path holds its finding; a pure rename, whose `diff --git` line is the only source of its paths, holds a finding under an octal-quoted name and, separately, under a name holding `\"`; a `---`/`+++` pair with no `diff --git` line above it holds a finding under an octal-quoted name and, separately, under a name holding `\"` and a space, whose lines end in a tab; a pure rename between unquoted paths holding a space is held as today
- ::S2:: Add `unquote` to `plugins/gh-solo/skills/pr-flow/scripts/post-review.py`, have `header_path` call it, and in `unpushed_paths` match each `diff --git` side as quoted or bare and unquote both it and the `---`/`+++` name
- ::S3:: Move the version in `plugins/gh-solo/.claude-plugin/plugin.json` to 6.0.8

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-11-28_GHI-313_hold-findings-on-paths-git-quotes.md`
- ::V2:: `bash plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh` passes, with every new quoted case watched failing on the pre-fix `plugins/gh-solo/skills/pr-flow/scripts/post-review.py`. Two cases are also watched failing on a mutation: the `\"` rename with the quoted side matched as `"[^"]*"`, and the unquoted-space rename, which passes pre-fix, with the bare side matched as `a/[^ ]*`
- ::V3:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md $(git diff --name-only origin/main...HEAD -- docs/plans) --plans docs/plans` exits zero
- ::V4:: `python3 scripts/version-check.py`
- ::V5:: `python3 scripts/manifest-check.py`

The bench feeds `build` diff text, so no gate sees what a real round's `git diff` writes beyond the shapes reproduced here. A round runs the installed plugin, not this branch, so the fix reaches a round only after a release ships it. `plugins/gh-solo` is off the agents-guru list on this stack, so that check is not a gate here.

## Open questions

None.

## Settled

None yet.
