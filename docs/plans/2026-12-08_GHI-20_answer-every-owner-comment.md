> 🤖 Written by AI --- read/modified by izkreny! 🤓

# Answer every owner comment in its thread

Issue #20 holds the acceptance criteria. This plan says how.

## Approach

**The rule goes into *Reading the threads* in `plugins/gh-solo/skills/pr-flow/workflows/reply.md`, above the comment table, as a property of the thread** (AC1). Every owner comment in an unresolved thread ends with exactly one agent reply beneath it. The same sentence carries the exception, so the two criteria cannot contradict: an owner comment that only acknowledges an agent reply already above it is owed nothing (AC5). It also states the test a later pass uses: an owner comment with an agent reply already beneath it is answered, so a second `reply` run or the next watch firing does not post again.

**The reason is stated in the present tense** (AC6): to the owner, an unanswered thread and an unread thread look the same, so silence cannot tell a recorded decision from a missed one.

**The table's rows split by position, not by tone** (AC2, N2). The decision row now prescribes a reply. The acknowledgement row splits in two:

- An agreement with no agent reply above it to acknowledge, such as a comment on a plan line that agrees with what the plan says, gets a reply.
- An acknowledgement of an agent reply already above it keeps the loop guard and gets nothing. The row says what loops: a reply to a comment that is itself a response to the agent's reply.

A finding is not an agent *reply*. So an "OK" under a finding stays an order, under the order row.

**The reply's shape** (AC3, AC4). An agreement gets a bare `Understood.`. A decision gets `Understood.` plus the one artifact the owner cannot otherwise see: the `## Settled` move by its `Q{n}`, or, past the cap, the held commit by its subject, never by its sha, marked as committed locally and not pushed. *The reply itself* in Step 2 states that *Post caps* is a ceiling and not a target. Nothing restates the comment, re-argues the decision or summarises the plan back.

**The reactions rows stay as they are** (AC5): an accepting reaction gets nothing, and 👀 and 😕 keep the canned answer.

**Review bodies and Conversation comments keep their rule.** Issue #20 is about threads. *Review bodies and Conversation comments* says "an acknowledgement-only body gets what an acknowledgement gets: nothing", which would point at a row that has changed. It now states that such a body gets nothing, without pointing at the row.

**The report stops counting a thread the owner wrote in as deliberately left alone** (AC7). Step 5 and item 6 of *One round, in order* list the threads left alone, and why. The reasons are now: the owner has not replied, the owner acknowledged an agent reply already above, or the thread is resolved. "Settled" is no longer one of them.

The commits are marked `fix`. The version moves from 6.1.0 to 6.1.1, by the patch, since #20 is a child of epic #242 (AC8). This branch is the bottom of #242's stack, cut from `main`, so its pull request targets `main`.

## Steps

- ::S1:: In `plugins/gh-solo/skills/pr-flow/workflows/reply.md`, add the thread rule, its exception, its repeat-pass test and its reason under *Reading the threads*
- ::S2:: Rewrite the decision row, and split the acknowledgement row into an agreement row and a loop-guard row
- ::S3:: State the reply's shape and that *Post caps* is a ceiling in *The reply itself*
- ::S4:: Reword the acknowledgement-only body sentence, and the left-alone reasons in item 6 and Step 5
- ::S5:: Move the version in `plugins/gh-solo/.claude-plugin/plugin.json` to 6.1.1

## Verification

- ::V1:: `python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py docs/plans/2026-12-08_GHI-20_answer-every-owner-comment.md`
- ::V2:: `python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md $(git diff --name-only origin/main...HEAD -- docs/plans) --plans docs/plans` exits zero, run unpiped (AC9)
- ::V3:: `python3 scripts/version-check.py` (AC10)
- ::V4:: `python3 scripts/manifest-check.py`
- ::V5:: `node skills/agents-guru/scripts/check.js plugins/gh-solo` exits zero

The change is prose an agent follows, so no gate proves an agent now answers a decision or skips an acknowledgement. The review round and the next real reply round are where that shows. The agents-guru check exited zero on `plugins/gh-solo` before any edit on this branch.

## Open questions

None.

## Settled

None yet.
