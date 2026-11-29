> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Check a tag's preconditions before push

Issue #317 holds the acceptance criteria. This plan says how.

## Approach

`scripts/release-check.py` (new) takes `<name> <sweep-issue>` and an optional `--tag <name>_<version>`. It runs `git fetch origin main`, then reads everything at the commit `git log -1 origin/main -- <package-dir>` names, never the working tree. A worktree here usually sits on a stack branch, whose version is not the trunk's.

The package directory is `plugins/<name>` or `skills/<name>`, whichever holds files at that `origin/main`. Neither is a usage error, exit 2.

The version is read through `scripts/version-check.py`, per N1. The new script loads it by path with `importlib`, since its filename has a hyphen, and uses its `PLUGIN_MANIFEST`, `SKILL_MANIFEST`, `git_show` and `declared_version`. Bytecode writing is turned off before the load, so `scripts/` grows no cache to ignore. `scripts/version-check.py` itself is not edited.

It prints the commit, as its short sha and subject, and the tag name `<name>_<version>`, before any refusal. Then it collects every refusal rather than stopping at the first. The exit codes are `scripts/version-check.py`'s: 0 clean, 1 refused, 2 a usage, `git` or `gh` error.

### The refusals

- AC2: `gh issue view <sweep-issue> --json state,labels`. It refuses a state other than `CLOSED`, and a label list without `<name>`, since each package's label is its name.
- AC3, without `--tag`: it refuses the tag name when `refs/tags/<tag>` resolves locally, or when `git ls-remote --tags origin refs/tags/<tag>` prints a line. The fetch of `main` brings no tags reliably, so the remote is asked directly.
- AC3, with `--tag`: the tag must exist locally, since it is what is checked, so only the remote half refuses.
- AC4: it refuses a `--tag` value that differs from the computed name. It refuses a tag whose `git cat-file -t` is not `tag`, which is a lightweight one. It refuses a tag whose `^{commit}` is not the printed commit.
- AC4, the message: its first line must be exactly `<name> <version>`, and the first non-blank line after it must open with `> 🤖`. Exactly, not a prefix, so `gh-solo 6.0.10` cannot pass for `gh-solo 6.0.1`. A blank line is skipped because git puts one between a subject and a body.

### The bench

`scripts/test-release-check.sh` (new) builds a bare repository as `origin` and a clone to run in. A stub `gh` on `PATH` prints an issue's JSON from a file the case writes. Fixture `git` calls read no global configuration, as in `scripts/test-version-check.sh`, so signing cannot stop a case.

Each refusal gets a case that must exit 1 and name it. The clean cases must exit 0: one without `--tag`, one with it. One case lands another package's commit after the target package's, and the script must print the older commit. One case leaves a different version in the clone's working tree, and the script must print the trunk's.

## Steps

- ::S1:: Write `scripts/test-release-check.sh` (new), every case above, and watch it fail against the missing script
- ::S2:: Write `scripts/release-check.py` (new) until the bench passes
- ::S3:: Watch each refusal case fail with that refusal's condition removed from the script, one at a time, then restore it
- ::S4:: In *The tag* of `AGENTS.md`, replace the fetch and `git log` lines of the command block with the script's run, and add the `--tag` run before the push
- ::S5:: Add the release check's bench to *The benches* in `.agents/gh-solo.md`, owed after any edit to either script

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-11-29_GHI-317_check-tag-before-push.md`
- ::V2:: `bash scripts/test-release-check.sh` exits 0, after it was watched failing on the missing script, and after each refusal case was watched failing with that refusal's condition removed from `scripts/release-check.py` (new)
- ::V3:: `python3 scripts/release-check.py gh-solo 81` exits 0 on this repository and prints `gh-solo_6.0.1`, and with `--tag gh-solo_6.0.0` it exits 1
- ::V4:: `python3 scripts/version-check.py "origin/fix/GHI-304_check-stacked-bump-against-parent...HEAD"` exits 0 after a `git fetch origin`
- ::V5:: `node skills/agents-guru/scripts/check.js AGENTS.md .agents/gh-solo.md .agents/dependencies.md`
- ::V6:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md docs/plans/2026-11-28_GHI-304_check-stacked-bump-against-parent.md docs/plans/2026-11-29_GHI-317_check-tag-before-push.md --plans docs/plans`

No gate cuts and pushes a real tag, since that is the owner's act after the sweep. The bench's scratch tags stand in for it. Nothing ties the sweep issue to the release it precedes, so a closed sweep for an earlier version passes.

## Open questions

None.

## Settled

None yet.
