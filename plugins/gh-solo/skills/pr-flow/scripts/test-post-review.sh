#!/usr/bin/env bash
# Every case has been watched refusing or building on the situation it names, because a check only ever seen to pass is indistinguishable from one that passes on everything.
set -euo pipefail

SCRIPT="$(cd "$(dirname "$0")" && pwd)/post-review.py"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

printf '%s\n' '> 🤖 Written by AI --- read/modified by human! 🤓' > "$WORK/disclaimer.txt"
printf '%s\n' 'Written by AI, no emoji prefix' > "$WORK/bad-disclaimer.txt"

python3 - "$SCRIPT" "$WORK" <<'PY'
import copy, json, subprocess, sys
from pathlib import Path

script, work = sys.argv[1], Path(sys.argv[2])
good_disclaimer = work / "disclaimer.txt"
bad_disclaimer = work / "bad-disclaimer.txt"

FINDING = {
    "index": 1,
    "axis": "spec",
    "severity": "high",
    "path": "app/models/group.rb",
    "line": 42,
    "side": "RIGHT",
    "failure_scenario": "A group created with no owner reaches #settle and raises on nil.",
    "finding": "The third acceptance criterion requires an owner at creation; this sets it after save.",
    "needs_owner": False,
}
# The pin and the reported head are equal in the default fixture because that is the ordinary case, and the cases pull them apart one at a time.
PIN = "9a1c4e7"
REVIEW = {"pr": 61, "pass": "review", "axes_run": ["standards", "spec"],
          "head": PIN, "findings": [FINDING]}
RERdefault = {
    "pr": 61,
    "pass": "re-review",
    "verdicts": [{"rf": 3, "closed": True, "why": "The owner is assigned inside the transaction."}],
    "findings": [],
}


def mutate(base, **changes):
    """A copy of base with top-level keys replaced; a key set to None is deleted."""
    out = copy.deepcopy(base)
    for key, value in changes.items():
        if value is None:
            out.pop(key, None)
        else:
            out[key] = value
    return out


def with_finding(base, **changes):
    """A copy of base whose single finding has those fields replaced or deleted."""
    out = copy.deepcopy(base)
    finding = out["findings"][0]
    for key, value in changes.items():
        if value is None:
            finding.pop(key, None)
        else:
            finding[key] = value
    return out


# `app/models/group.rb` is FINDING's own path, so this diff holds that finding while OTHER_DIFF, touching no finding's file, threads it.
GROUP_DIFF = """diff --git a/app/models/group.rb b/app/models/group.rb
index 1111111..2222222 100644
--- a/app/models/group.rb
+++ b/app/models/group.rb
@@ -42,0 +43 @@ class Group
+  validates :owner, presence: true
"""
OTHER_DIFF = """diff --git a/README.md b/README.md
index 3333333..4444444 100644
--- a/README.md
+++ b/README.md
@@ -1,0 +2 @@
+a line
"""
# The pull request's own diff, which shows FINDING's line 42 on both sides, so every case not about the anchor check passes it.
PR_DIFF = """diff --git a/app/models/group.rb b/app/models/group.rb
index 1111111..2222222 100644
--- a/app/models/group.rb
+++ b/app/models/group.rb
@@ -39,7 +39,8 @@ class Group
   belongs_to :owner
   has_many :members

+  validates :owner, presence: true
   def settle
     members.each(&:settle)
   end
 end
diff --git a/docs/a plan.md b/docs/a plan.md
index 5555555..6666666 100644
--- a/docs/a plan.md\t
+++ b/docs/a plan.md\t
@@ -40,5 +40,5 @@
 one
 two
-three
+three, changed
 four
 five
"""
PLAN_BLOCK = """diff --git a/docs/plans/2026-11-28_GHI-61_add-owner.md b/docs/plans/2026-11-28_GHI-61_add-owner.md
new file mode 100644
index 0000000..7777777
--- /dev/null
+++ b/docs/plans/2026-11-28_GHI-61_add-owner.md
@@ -0,0 +1,3 @@
+# Add an owner
+
+## Steps
"""
PR_DIFF += PLAN_BLOCK
# WHY: The branch's plan file, which PR_DIFF adds, so `run_build` can pass it by default and every case not about it builds as before.
PLAN = "docs/plans/2026-11-28_GHI-61_add-owner.md"
SHAPELESS_DIFF = "these are notes about a diff, not a diff\n"
# WHY: taken from real ranges rather than written by hand, because these are the shapes a reader requiring the `---`/`+++` pair refuses, taking the re-review down with it.
RENAME_DIFF = """diff --git a/app/models/group.rb b/app/models/team.rb
similarity index 100%
rename from app/models/group.rb
rename to app/models/team.rb
"""
MODE_DIFF = """diff --git a/scripts/run.sh b/scripts/run.sh
old mode 100644
new mode 100755
"""
BINARY_DIFF = """diff --git a/app/models/group.rb b/app/models/group.rb
new file mode 100644
index 0000000..1111111
Binary files /dev/null and b/app/models/group.rb differ
"""


# WHY: this argument list is built here rather than read from `workflows/review.md`, so a change to either block of `build` arguments there owes this one the same change.
def run_build(data, disclaimer=None, continue_from=0, name="case", diff=None,
              anchored_at="__auto__", pinned_head="__auto__", head_now="__auto__",
              added_paths="", verdicts_out="__auto__", pr_diff=PR_DIFF, plan_file=PLAN):
    findings = work / f"{name}.json"
    findings.write_text(json.dumps(data), encoding="utf-8")
    out = work / f"{name}.payload.json"
    cmd = ["python3", script, "build",
           "--findings", str(findings),
           "--disclaimer-file", str(disclaimer or good_disclaimer),
           "--continue-from", str(continue_from),
           "--out", str(out)]
    if diff is not None:
        d = work / f"{name}.diff"
        d.write_text(diff, encoding="utf-8")
        cmd += ["--unpushed-diff", str(d)]
    if anchored_at == "__auto__":
        anchored_at = "1bb80f6" if data.get("pass") == "re-review" else None
    if anchored_at is not None:
        cmd += ["--anchored-at", anchored_at]
    # The pair belongs to the full pass, so a case naming either explicitly is testing that boundary.
    review_pass = data.get("pass") == "review"
    if pinned_head == "__auto__":
        pinned_head = PIN if review_pass else None
    if pinned_head is not None:
        cmd += ["--pinned-head", pinned_head]
    if head_now == "__auto__":
        head_now = PIN if review_pass else None
    if head_now is not None:
        cmd += ["--head-now", head_now]
    if verdicts_out == "__auto__":
        verdicts_out = True if data.get("pass") == "re-review" else None
    if verdicts_out:
        cmd += ["--verdicts-out", str(work / f"{name}.verdicts.json")]
    if isinstance(added_paths, Path):
        cmd += ["--added-paths", str(added_paths)]
    elif added_paths is not None:
        a = work / f"{name}.added"
        a.write_text(added_paths, encoding="utf-8")
        cmd += ["--added-paths", str(a)]
    # WHY: every real pull request's diff shows its plan, so a case's own diff gains the default plan's block rather than refusing on it.
    if isinstance(pr_diff, str) and plan_file == PLAN and PLAN not in pr_diff:
        pr_diff += PLAN_BLOCK
    if isinstance(pr_diff, Path):
        cmd += ["--pr-diff", str(pr_diff)]
    elif pr_diff is not None:
        p = work / f"{name}.pr.diff"
        p.write_text(pr_diff, encoding="utf-8")
        cmd += ["--pr-diff", str(p)]
    if plan_file is not None:
        cmd += ["--plan-file", plan_file]
    return subprocess.run(cmd, capture_output=True, text=True), out


def run_highest(comments, reviews=None, name="case"):
    c = work / f"{name}.comments.json"
    r = work / f"{name}.reviews.json"
    c.write_text(json.dumps(comments), encoding="utf-8")
    r.write_text(json.dumps(reviews if reviews is not None else []), encoding="utf-8")
    return subprocess.run(
        ["python3", script, "highest-id", "--comments", str(c), "--reviews", str(r)],
        capture_output=True, text=True)


def run_verify(payload, comments, reviews=None, name="case"):
    p = work / f"{name}.payload.json"
    c = work / f"{name}.comments.json"
    r = work / f"{name}.reviews.json"
    p.write_text(json.dumps(payload), encoding="utf-8")
    c.write_text(json.dumps(comments), encoding="utf-8")
    r.write_text(json.dumps(reviews if reviews is not None else []), encoding="utf-8")
    return subprocess.run(
        ["python3", script, "verify", "--payload", str(p),
         "--comments", str(c), "--reviews", str(r)],
        capture_output=True, text=True)


def run_followup(entries, disclaimer=None, name="case"):
    e = work / f"{name}.entries.json"
    out = work / f"{name}.followup.json"
    e.write_text(json.dumps(entries), encoding="utf-8")
    proc = subprocess.run(
        ["python3", script, "followup", "--entries", str(e),
         "--disclaimer-file", str(disclaimer or good_disclaimer), "--out", str(out)],
        capture_output=True, text=True)
    return proc, out


def followup_review(*entries):
    """The second Review a round posts, carrying what it did about its held findings."""
    block = json.dumps({"gh_solo_held_followup": list(entries)}, ensure_ascii=False, indent=1)
    return {"body": "> \U0001f916 h\n\nHeld follow-up.\n\n```json\n" + block + "\n```"}


def run_release(reviews, comments, disclaimer=None, name="case", cwd=None, base="HEAD~2"):
    r = work / f"{name}.reviews.json"
    c = work / f"{name}.comments.json"
    out = work / f"{name}.release.json"
    replies = work / f"{name}.replies.json"
    r.write_text(json.dumps(reviews), encoding="utf-8")
    c.write_text(json.dumps(comments), encoding="utf-8")
    proc = subprocess.run(
        ["python3", script, "release",
         "--reviews", str(r), "--comments", str(c),
         "--disclaimer-file", str(disclaimer or good_disclaimer),
         "--out", str(out), "--replies-out", str(replies), "--base", base],
        capture_output=True, text=True, cwd=cwd)
    return proc, out, replies


def run_unthreaded(reviews, comments, name="case"):
    r = work / f"{name}.reviews.json"
    c = work / f"{name}.comments.json"
    r.write_text(json.dumps(reviews), encoding="utf-8")
    c.write_text(json.dumps(comments), encoding="utf-8")
    return subprocess.run(
        ["python3", script, "unthreaded", "--reviews", str(r), "--comments", str(c)],
        capture_output=True, text=True)


def run_passes(reviews, name="case"):
    r = work / f"{name}.reviews.json"
    r.write_text(json.dumps(reviews), encoding="utf-8")
    return subprocess.run(
        ["python3", script, "passes", "--reviews", str(r)],
        capture_output=True, text=True)


def run_discard(head=PIN, why="the post refused with 422", disclaimer=None, name="case"):
    out = work / f"{name}.discard.json"
    proc = subprocess.run(
        ["python3", script, "discard",
         "--disclaimer-file", str(disclaimer or good_disclaimer),
         "--head", head, "--why", why, "--out", str(out)],
        capture_output=True, text=True)
    return proc, out


def pass_review(*, marker=True):
    """A record Review of the kind `passes` counts, or one of the kind it must not."""
    body = "> \U0001f916 h\n\nRound record.\n"
    if marker:
        body += "\n- ::gh-solo-pass:: one full reviewer pass\n"
    return {"body": body}


GIT_ENV = {"GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_SYSTEM": "/dev/null",
           "GIT_AUTHOR_NAME": "b", "GIT_AUTHOR_EMAIL": "b@b",
           "GIT_COMMITTER_NAME": "b", "GIT_COMMITTER_EMAIL": "b@b", "PATH": "/usr/bin:/bin"}


def git_fixture(name, first_lines, second_lines, third_lines=None, inter_hunk=None):
    """A throwaway repository whose commits move the lines of one file.

    `release` brings a held finding's line forward with `git diff <at>..HEAD`, so the only
    honest bench for it is a real range. Returns the directory and the sha of the commit
    before the last, which is the `at` a ledger entry would carry; the first commit stands
    for the pull request's base.
    """
    repo = work / f"repo-{name}"
    (repo / "app" / "models").mkdir(parents=True)
    target = repo / "app" / "models" / "group.rb"
    env = GIT_ENV

    def git(*args):
        subprocess.run(["git", *args], cwd=repo, env=env, check=True,
                       capture_output=True, text=True)

    git("init", "-q", "-b", "main")
    if inter_hunk is not None:
        # WHY: the repository's own config is what reaches `release`, which runs with the user's git config rather than GIT_ENV.
        git("config", "diff.interHunkContext", str(inter_hunk))
    target.write_text("\n".join(first_lines) + "\n", encoding="utf-8")
    git("add", "-A"); git("commit", "-q", "-m", "first")
    at = subprocess.run(["git", "rev-parse", "HEAD"], cwd=repo, env=env,
                        capture_output=True, text=True).stdout.strip()
    target.write_text("\n".join(second_lines) + "\n", encoding="utf-8")
    git("add", "-A"); git("commit", "-q", "-m", "second")
    if third_lines is not None:
        at = subprocess.run(["git", "rev-parse", "HEAD"], cwd=repo, env=env,
                            capture_output=True, text=True).stdout.strip()
        target.write_text("\n".join(third_lines) + "\n", encoding="utf-8")
        git("add", "-A"); git("commit", "-q", "-m", "third")
    return repo, at


BASE = [f"line {n}" for n in range(1, 61)]
# The pull request's base differs from BASE at the held line, because GitHub anchors a thread only on a line its diff shows, and a fixture whose base already held the line would pass a release GitHub refuses.
PRE = BASE[:41] + ["base 42"] + BASE[42:]


# Its last commit appends below every line, so nothing shifts and each case tests what it says rather than the arithmetic.
SHARED_REPO, SHARED_AT = None, "0000000"


def ledger_review(*entries):
    """A submitted review shaped like the one record_body writes: a row per finding, whose
    `RF{n}` is what highest-id reads, and the fenced ledger release reads back."""
    block = json.dumps({"gh_solo_held": list(entries)}, ensure_ascii=False, indent=1)
    rows = "\n".join(
        f"- ::RF{e.get('rf')}:: \U0001f534 high {e.get('path')}:{e.get('line')}"
        " - no thread yet, held for the push"
        for e in entries
    )
    return {"body": "> \U0001f916 h\n\nScoped re-review.\n\n" + rows
                    + "\n\n```json\n" + block + "\n```"}


def held_entry(rf=7, at=None, **changes):
    entry = {**copy.deepcopy(FINDING), "rf": rf, "at": at or SHARED_AT}
    for key, value in changes.items():
        if value is None:
            entry.pop(key, None)
        else:
            entry[key] = value
    return entry


MUST_REFUSE = [
    ("severity outside the scale", with_finding(REVIEW, severity="critical"), 0),
    ("severity unrated, which no reviewer may give", with_finding(REVIEW, severity="unrated"), 0),
    ("axis unrated, which no reviewer may give", with_finding(REVIEW, axis="unrated"), 0),
    ("axes_run naming unrated", mutate(REVIEW, axes_run=["unrated"]), 0),
    ("severity missing", with_finding(REVIEW, severity=None), 0),
    ("side neither RIGHT nor LEFT", with_finding(REVIEW, side="BOTH"), 0),
    ("axis outside the set", with_finding(REVIEW, axis="performance"), 0),
    ("path missing", with_finding(REVIEW, path=None), 0),
    ("path empty", with_finding(REVIEW, path="   "), 0),
    ("line zero", with_finding(REVIEW, line=0), 0),
    ("line not an integer", with_finding(REVIEW, line="42"), 0),
    ("failure scenario empty", with_finding(REVIEW, failure_scenario="  "), 0),
    ("finding text empty", with_finding(REVIEW, finding=""), 0),
    ("needs_owner missing", with_finding(REVIEW, needs_owner=None), 0),
    ("needs_owner not a boolean", with_finding(REVIEW, needs_owner="no"), 0),
    ("suggestion fence in the finding",
     with_finding(REVIEW, finding="Use this instead:\n```suggestion\nx = 1\n```"), 0),
    ("suggestion fence in the failure scenario",
     with_finding(REVIEW, failure_scenario="```suggestion\nx = 1\n```"), 0),
    ("local indices have a gap",
     mutate(REVIEW, findings=[FINDING, {**copy.deepcopy(FINDING), "index": 3}]), 0),
    ("local indices repeat",
     mutate(REVIEW, findings=[FINDING, copy.deepcopy(FINDING)]), 0),
    ("pass is not a known pass", mutate(REVIEW, **{"pass": "audit"}), 0),
    ("review pass with empty axes_run", mutate(REVIEW, axes_run=[]), 0),
    ("review pass with axes_run missing", mutate(REVIEW, axes_run=None), 0),
    ("axes_run holds something that is not an axis", mutate(REVIEW, axes_run=["vibes"]), 0),
    ("re-review with neither verdicts nor findings", mutate(RERdefault, verdicts=[]), 0),
    ("re-review with verdicts missing", mutate(RERdefault, verdicts=None, findings=[FINDING]), 0),
    ("re-review with verdicts not a list", mutate(RERdefault, verdicts={}, findings=[FINDING]), 0),
    ("verdict with an empty why", mutate(RERdefault, verdicts=[{"rf": 3, "closed": True, "why": " "}]), 0),
    ("verdict closed not a boolean", mutate(RERdefault, verdicts=[{"rf": 3, "closed": "yes", "why": "x"}]), 0),
    # A typed marker under the rendered one would show two states, and resolve-closed reads a closing one wherever it sits.
    ("a verdict's why carrying a marker",
     mutate(RERdefault, verdicts=[{"rf": 3, "closed": False, "why": "::RF3::CLOSED:: Still reachable."}]), 0),
    ("verdict rf not a positive integer", mutate(RERdefault, verdicts=[{"rf": 0, "closed": True, "why": "x"}]), 0),
    # The why is posted as the thread reply, so a fence in it renders the same commit button a finding's would.
    ("suggestion fence in a verdict's why",
     mutate(RERdefault, verdicts=[{"rf": 3, "closed": False, "why": "```suggestion\nx = 1\n```"}]), 0),
]

MUST_BUILD = [
    ("one valid finding", REVIEW, 0, ["RF1", "round record"], None),
    ("continues from the highest id on the pull request", REVIEW, 7, ["RF8"], None),
    ("zero findings still builds the record", mutate(REVIEW, findings=[]), 0,
     ["no findings"], None),
    ("re-review with verdicts and no new defect", RERdefault, 3,
     ["no findings", "re-review record"], GROUP_DIFF),
    # Resolve-closed reads only a marker naming the thread's own id, so a quoted one for another id misleads nothing, and a reviewer quoting the input it tested must not stop the round.
    ("a verdict's why quoting another finding's marker",
     mutate(RERdefault, verdicts=[{"rf": 3, "closed": True,
                                   "why": "The entry `::RF9::CLOSED:: x` now exits 2."}]), 3,
     ["re-review record"], GROUP_DIFF),
    ("re-review with findings and no verdicts",
     mutate(RERdefault, verdicts=[], findings=[FINDING]), 3,
     ["RF4", "re-review record", "1 new finding(s) threaded"], OTHER_DIFF),
    ("re-review whose new defect is on a file the fixes did not touch",
     mutate(RERdefault, findings=[FINDING]), 3, ["RF4", "1 new finding(s) threaded, 0 held"],
     OTHER_DIFF),
    ("re-review with no unpushed commits at all holds nothing",
     mutate(RERdefault, findings=[FINDING]), 3, ["RF4", "0 held"], ""),
    ("a rename-only range still names its files",
     mutate(RERdefault, findings=[FINDING]), 3, ["RF4", "1 held"], RENAME_DIFF),
    ("a mode-only range holds nothing and refuses nothing",
     mutate(RERdefault, findings=[FINDING]), 3, ["RF4", "0 held"], MODE_DIFF),
    ("a binary-only range still names its file",
     mutate(RERdefault, findings=[FINDING]), 3, ["RF4", "1 held"], BINARY_DIFF),
    # The finding points at a line only the unpushed fix commits carry, so it stays out of the `comments` array, which is what stops the atomic call answering 422.
    ("re-review whose new defect is on a file the fixes touched",
     mutate(RERdefault, findings=[FINDING]), 3,
     ["RF4", "HELD", "0 new finding(s) threaded, 1 held", "gh_solo_held",
      "Held for the push", FINDING["failure_scenario"]],
     GROUP_DIFF),
]

fails = 0

print("must refuse (exit 2):")
for name, data, continue_from in MUST_REFUSE:
    slug = "".join(c if c.isalnum() else "-" for c in name)
    # WHY: a re-review given no diff refuses on that alone, so without one these cases would never reach the check they name.
    diff = OTHER_DIFF if data.get("pass") == "re-review" else None
    proc, out = run_build(data, continue_from=continue_from, name=slug, diff=diff)
    ok = proc.returncode == 2 and not out.exists()
    fails += not ok
    detail = "" if ok else f"  (exit {proc.returncode}, payload written: {out.exists()})"
    print(f"  {'ok  ' if ok else 'FAIL'} {name}{detail}")

print("\nmust refuse on the disclaimer (exit 2):")
proc, out = run_build(REVIEW, disclaimer=bad_disclaimer, name="bad-disclaimer-case")
ok = proc.returncode == 2 and not out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} disclaimer without the emoji prefix")

proc, out = run_build(REVIEW, continue_from=-1, name="negative-continue")
ok = proc.returncode == 2 and not out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} negative --continue-from")

print("\nmust refuse on the unpushed diff (exit 2):")
# Missing on a re-review it leaves nothing able to tell an anchorable finding from one only the fixes carry, and GitHub answers a thread on the second with a 422.
cases = [
    ("--unpushed-diff on a review pass", REVIEW, GROUP_DIFF),
    ("--unpushed-diff missing on a re-review", mutate(RERdefault, findings=[FINDING]), None),
    ("a diff with content but no file header",
     mutate(RERdefault, findings=[FINDING]), SHAPELESS_DIFF),
]
for name, data, diff in cases:
    slug = "ud-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug, diff=diff)
    ok = proc.returncode == 2 and not out.exists()
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\nmust refuse on the anchor head (exit 2):")
# Without it the release would replay a number counted before the round's later commits landed.
cases = [
    ("--anchored-at on a review pass", REVIEW, None, "1bb80f6"),
    ("--anchored-at missing on a re-review",
     mutate(RERdefault, findings=[FINDING]), GROUP_DIFF, None),
    ("--anchored-at that is not a sha",
     mutate(RERdefault, findings=[FINDING]), GROUP_DIFF, "the-head"),
]
for name, data, diff, at in cases:
    slug = "aa-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug, diff=diff, anchored_at=at)
    ok = proc.returncode == 2 and not out.exists()
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\nmust refuse on the verdicts file (exit 2):")
# Missing on a re-review, the round has no rendered body to post, so a verdict would reach its thread with no state named.
for name, data, flag in [("--verdicts-out on a review pass", REVIEW, True),
                         ("--verdicts-out missing on a re-review", RERdefault, False)]:
    slug = "vo-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug, diff=GROUP_DIFF if flag is False else None,
                          verdicts_out=flag)
    ok = proc.returncode == 2 and not out.exists() and "--verdicts-out" in proc.stderr
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\nbuild renders every verdict's state (exit 0):")
# A verdict whose prose explains its state without naming it leaves the owner unable to tell closed from open.
VERDICTS = [{"rf": 3, "closed": True, "why": "The owner is assigned inside the transaction."},
            {"rf": 4, "closed": False, "why": "The scenario still reaches the nil through Group#close."}]
proc, out = run_build(mutate(RERdefault, verdicts=VERDICTS), continue_from=4, name="vo-render",
                      diff=GROUP_DIFF)
rendered = work / "vo-render.verdicts.json"
ok = proc.returncode == 0 and rendered.exists()
if ok:
    got = {v["rf"]: v for v in json.loads(rendered.read_text(encoding="utf-8"))}
    ok = (sorted(got) == [3, 4]
          and got[3]["closed"] is True and got[4]["closed"] is False
          and all(v["body"].startswith("> \U0001f916") and "re-review verdict" in v["body"]
                  for v in got.values())
          and "\n\n::RF3::CLOSED:: The owner is assigned" in got[3]["body"]
          and "\n\n::RF4::OPEN:: The scenario still reaches" in got[4]["body"]
          and "CLOSED" not in got[4]["body"])
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a closed and a not-closed verdict each open with their own marker")

print("\nmust refuse a LEFT anchor on a path the pull request adds (exit 2):")
# An added file has no base side, so GitHub answers the whole atomic post 422, and a held one would reserve an id release can never thread.
ADDED = "docs/a plan.md\0app/models/group.rb\0"
cases = [
    ("a LEFT finding on an added path", with_finding(REVIEW, side="LEFT"), None),
    ("a held LEFT finding on an added path",
     mutate(RERdefault, findings=[dict(FINDING, side="LEFT")]), GROUP_DIFF),
]
for name, data, diff in cases:
    slug = "ap-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug, diff=diff, added_paths=ADDED)
    ok = (proc.returncode == 2 and not out.exists()
          and "findings[0]" in proc.stderr and "the pull request adds" in proc.stderr)
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

# A failed `git diff --output` writes no file, and this stop is what keeps that from reading as a branch that adds nothing.
proc, out = run_build(REVIEW, name="ap-missing", added_paths=work / "no-such.added")
ok = proc.returncode != 0 and not out.exists() and "added paths not found" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} an added-paths file git never wrote  (exit {proc.returncode})")

print("\nmust build an anchor whose side the file has (exit 0):")
cases = [
    ("a RIGHT finding on an added path", REVIEW, ADDED),
    ("a LEFT finding on a path the pull request only changes",
     with_finding(REVIEW, side="LEFT"), "docs/a plan.md\0"),
]
for name, data, added in cases:
    slug = "ab-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug, added_paths=added)
    ok = proc.returncode == 0 and out.exists()
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

# WHY: the bases differ by side, so a LEFT line the RIGHT range happens to cover is the case that tells a side-blind check apart.
SPLIT_DIFF = """diff --git a/app/models/group.rb b/app/models/group.rb
index 1111111..2222222 100644
--- a/app/models/group.rb
+++ b/app/models/group.rb
@@ -10,3 +40,5 @@ class Group
 a
+b
+c
 d
 e
"""
RENAMED_DIFF = """diff --git a/app/models/old.rb b/app/models/team.rb
similarity index 90%
rename from app/models/old.rb
rename to app/models/team.rb
index 1111111..2222222 100644
--- a/app/models/old.rb
+++ b/app/models/team.rb
@@ -40,3 +40,4 @@ class Team
 a
+b
 c
 d
"""
QUOTED_DIFF = PR_DIFF + """diff --git "a/docs/\\303\\251t\\303\\251.md" "b/docs/\\303\\251t\\303\\251.md"
index 7777777..8888888 100644
--- "a/docs/\\303\\251t\\303\\251.md"
+++ "b/docs/\\303\\251t\\303\\251.md"
@@ -1 +1 @@
-x
+y
"""

print("\nmust refuse an anchor the pull request's diff does not show (exit 2):")
# GitHub answers such an anchor 422 for the whole atomic post without naming it, so build names it instead.
cases = [
    ("a RIGHT finding outside every hunk", with_finding(REVIEW, line=120), PR_DIFF, None,
     "app/models/group.rb:120"),
    ("a finding on a file the diff does not touch", with_finding(REVIEW, path="lib/other.rb"),
     PR_DIFF, None, "lib/other.rb:42"),
    ("a LEFT finding on a line only the RIGHT side shows", with_finding(REVIEW, side="LEFT"),
     SPLIT_DIFF, None, "app/models/group.rb:42"),
    ("a finding under a renamed file's old path",
     with_finding(REVIEW, path="app/models/old.rb"), RENAMED_DIFF, None, "app/models/old.rb:42"),
    ("a finding on an untouched path beside a path git quoted",
     with_finding(REVIEW, path="lib/other.rb"), QUOTED_DIFF, None, "lib/other.rb:42"),
    ("a finding outside the hunks of a path git quoted",
     with_finding(REVIEW, path="docs/été.md", line=99), QUOTED_DIFF, None, "docs/été.md:99"),
    ("an unheld re-review finding outside every hunk",
     mutate(RERdefault, findings=[dict(FINDING, line=120)]), PR_DIFF, OTHER_DIFF,
     "app/models/group.rb:120"),
]
for name, data, pr_diff, diff, where in cases:
    slug = "ad-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug, diff=diff, pr_diff=pr_diff)
    ok = (proc.returncode == 2 and not out.exists()
          and "findings[0] (index 1)" in proc.stderr and where in proc.stderr)
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

# A Latin-1 file git does not call binary puts a non-UTF-8 byte in a content line, which must not take the round down.
latin = work / "latin.pr.diff"
latin.write_bytes(PR_DIFF.encode("utf-8") + b"diff --git a/notes.txt b/notes.txt\n"
                  b"--- a/notes.txt\n+++ b/notes.txt\n@@ -1 +1 @@\n-caf\xe9\n+cafe\n")
proc, out = run_build(REVIEW, name="ad-latin", pr_diff=latin)
ok = proc.returncode == 0 and out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a diff holding a non-UTF-8 byte still builds  (exit {proc.returncode})")

# Under `diff.noprefix` git drops the a/ and b/ prefixes, and stripping two characters regardless would refuse every valid finding.
NOPREFIX_DIFF = PR_DIFF.replace("--- a/", "--- ").replace("+++ b/", "+++ ")
proc, out = run_build(REVIEW, name="ad-noprefix", pr_diff=NOPREFIX_DIFF)
ok = (proc.returncode == 2 and not out.exists()
      and "+++ app/models/group.rb" in proc.stderr and "--src-prefix=a/" in proc.stderr)
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a diff written without the a/ and b/ prefixes  (exit {proc.returncode})")

proc, out = run_build(REVIEW, name="ad-missing", pr_diff=work / "no-such.pr.diff")
ok = proc.returncode != 0 and not out.exists() and "pr diff not found" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a pr-diff file git never wrote  (exit {proc.returncode})")

print("\nmust build an anchor the pull request's diff shows, or cannot test (exit 0):")
cases = [
    ("a RIGHT finding on a line the diff shows", REVIEW, PR_DIFF, None, "0 held"),
    ("a finding on a path holding a space, which git ends with a tab",
     with_finding(REVIEW, path="docs/a plan.md"), PR_DIFF, None, "0 held"),
    ("a LEFT finding on a line the base side shows",
     with_finding(REVIEW, side="LEFT", line=11), SPLIT_DIFF, None, "0 held"),
    ("a finding under a renamed file's new path",
     with_finding(REVIEW, path="app/models/team.rb"), RENAMED_DIFF, None, "0 held"),
    ("a held finding outside every hunk",
     mutate(RERdefault, findings=[dict(FINDING, line=120)]), PR_DIFF, GROUP_DIFF, "1 held"),
    ("a finding on a path git quoted, read decoded",
     with_finding(REVIEW, path="docs/été.md", line=1), QUOTED_DIFF, None, "0 held"),
]
for name, data, pr_diff, diff, want in cases:
    slug = "as-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug, diff=diff, pr_diff=pr_diff)
    ok = proc.returncode == 0 and out.exists() and want in proc.stdout
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")


def pr_shows(old, new):
    """A pull request diff showing line 42 on both sides of the file git names `old` and `new`, so a finding there that is not held builds with `0 held` rather than refusing."""
    return (f"diff --git {old} {new}\n--- {old}\n+++ {new}\n"
            "@@ -40,5 +40,5 @@\n a\n b\n-c\n+c, changed\n d\n e\n")


print("\nmust hold a finding on a path git quoted in the unpushed diff (exit 0):")
# WHY: each header is the shape git writes, reproduced in a scratch repository; the renames and the lone pairs each leave one header line as the only source of the path, so neither line can pass for the other.
OCTAL = '"a/docs/\\304\\215\\305\\241\\305\\276.md"', '"b/docs/\\304\\215\\305\\241\\305\\276.md"'
QUOTE = '"a/docs/say \\"hi\\".md"', '"b/docs/say \\"hi\\".md"'
cases = [
    ("a full header quoted on both sides", "docs/čšž.md",
     f"diff --git {OCTAL[0]} {OCTAL[1]}\nindex 1111111..2222222 100644\n"
     f"--- {OCTAL[0]}\n+++ {OCTAL[1]}\n@@ -42,0 +43 @@\n+x\n", pr_shows(*OCTAL)),
    ("a pure rename to an octal-quoted name", "docs/ž.md",
     'diff --git a/docs/plain.md "b/docs/\\305\\276.md"\nsimilarity index 100%\n'
     'rename from docs/plain.md\nrename to "docs/\\305\\276.md"\n',
     pr_shows('"a/docs/\\305\\276.md"', '"b/docs/\\305\\276.md"')),
    # WHY: a bare side that could reach past a `"` would end inside the quoted side, at its ` b/`.
    ("a pure rename to a quoted name holding \" b/\"", "notes/plan b/ž.md",
     'diff --git a/notes/x.md "b/notes/plan b/\\305\\276.md"\nsimilarity index 100%\n'
     'rename from notes/x.md\nrename to "notes/plan b/\\305\\276.md"\n',
     pr_shows('"a/notes/plan b/\\305\\276.md"', '"b/notes/plan b/\\305\\276.md"')),
    ("a pure rename from a name holding a double quote", 'docs/say "hi".md',
     f'diff --git {QUOTE[0]} b/docs/said.md\nsimilarity index 100%\n'
     'rename from "docs/say \\"hi\\".md"\nrename to docs/said.md\n', pr_shows(*QUOTE)),
    ("a lone ---/+++ pair, octal-quoted", "docs/čšž.md",
     f"--- {OCTAL[0]}\n+++ {OCTAL[1]}\n@@ -42,0 +43 @@\n+x\n", pr_shows(*OCTAL)),
    ("a lone ---/+++ pair holding a double quote and a space, ended by a tab", 'docs/say "hi".md',
     f"--- {QUOTE[0]}\t\n+++ {QUOTE[1]}\t\n@@ -42,0 +43 @@\n+x\n", pr_shows(*QUOTE)),
    ("a pure rename between unquoted names holding a space", "docs/the plan.md",
     "diff --git a/docs/a plan.md b/docs/the plan.md\nsimilarity index 100%\n"
     "rename from docs/a plan.md\nrename to docs/the plan.md\n",
     pr_shows("a/docs/the plan.md", "b/docs/the plan.md")),
]
for name, path, diff, pr_diff in cases:
    slug = "qh-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(mutate(RERdefault, findings=[dict(FINDING, path=path)]),
                          continue_from=3, name=slug, diff=diff, pr_diff=pr_diff)
    ok = proc.returncode == 0 and out.exists() and "1 held" in proc.stdout
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\nmust refuse on the pinned head (exit 2):")
# A merged message would leave the owner unable to tell a reviewer that read something else from a pull request that moved after the pin.

# Each case names a string only its own check emits, because an exit code alone proves nothing about which check fired.
cases = [
    ("the reviewer read something other than the pin",
     mutate(REVIEW, head="beef123"), PIN, PIN, "was told to read"),
    ("the pull request moved after the pin was issued",
     REVIEW, PIN, "beef123", "moved from"),
    ("--pinned-head missing on a review pass", REVIEW, None, PIN,
     "--pinned-head is missing"),
    ("--head-now missing on a review pass", REVIEW, PIN, None,
     "--head-now is missing"),
    ("--pinned-head that is not a sha", REVIEW, "the-head", PIN,
     "--pinned-head is not a commit sha"),
    ("--head-now that is not a sha", REVIEW, PIN, "the-head",
     "--head-now is not a commit sha"),
    ("a reported head that is not a sha",
     mutate(REVIEW, head="the-head"), PIN, PIN, "head is not a commit sha"),
    ("a review pass whose reviewer reported no head",
     mutate(REVIEW, head=None), PIN, PIN, "head is missing on a review pass"),
    ("--pinned-head on a re-review",
     mutate(RERdefault, findings=[FINDING]), PIN, None,
     "--pinned-head was given on a re-review"),
    ("--head-now on a re-review",
     mutate(RERdefault, findings=[FINDING]), None, PIN,
     "--head-now was given on a re-review"),
    ("a reported head on a re-review",
     mutate(RERdefault, findings=[FINDING], head=PIN), None, None,
     "head was given on a re-review"),
]
for name, data, pin, now, wants in cases:
    slug = "ph-" + "".join(c if c.isalnum() else "-" for c in name)
    diff = GROUP_DIFF if data.get("pass") == "re-review" else None
    proc, out = run_build(data, continue_from=3, name=slug, diff=diff,
                          pinned_head=pin, head_now=now)
    ok = proc.returncode == 2 and not out.exists() and wants in proc.stderr
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\nthe record must say which head was reviewed (exit 0):")
cases = [
    ("the record names the pin", REVIEW, ["Reviewed at", PIN]),
]
for name, data, wants in cases:
    slug = "rh-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=3, name=slug)
    ok = proc.returncode == 0 and out.exists()
    if ok:
        body = json.loads(out.read_text(encoding="utf-8"))["body"]
        missing = [w for w in wants if w not in body]
        ok = not missing
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\nmust build (exit 0):")
for name, data, continue_from, wants, diff in MUST_BUILD:
    slug = "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, continue_from=continue_from, name=slug, diff=diff)
    ok = proc.returncode == 0 and out.exists()
    if ok:
        payload = json.loads(out.read_text(encoding="utf-8"))
        blob = proc.stdout + json.dumps(payload, ensure_ascii=False)
        missing = [w for w in wants if w not in blob]
        ok = not missing
        if payload["comments"] and not payload["comments"][0]["body"].startswith("> 🤖"):
            ok = False
        # The absence from the comments array is the whole fix, so it is asserted rather than left to the wants list.
        if "HELD" in proc.stdout and payload["comments"]:
            ok = False
        # A round records and never approves, so an APPROVE event here would let the record stand in for the owner's judgement.
        if payload.get("event") != "COMMENT":
            ok = False
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}")

print("\nverify must refuse (exit 2):")
payload = {"comments": [{"path": "a.rb", "line": 1, "side": "RIGHT", "body": "RF1 x"},
                        {"path": "b.rb", "line": 2, "side": "RIGHT", "body": "RF2 x"}]}
cases = [
    ("a finding that never landed",
     [{"path": "a.rb", "line": 1, "body": "> 🤖 h\n\nRF1 x"},
      {"path": "zzz.rb", "line": 9, "body": "> 🤖 h\n\nRF9 x"}]),
    ("a listing read without --paginate, so a slice",
     [{"path": "a.rb", "line": 1, "body": "> 🤖 h\n\nRF1 x"}]),
    # A path:line check and a count of RF-marked threads both pass here, because an earlier round left RF7 and RF8 on the very lines this round posted to.
    ("a later round missing, with an earlier round on the same lines",
     [{"path": "a.rb", "line": 1, "body": "> 🤖 h\n\nRF7 old"},
      {"path": "b.rb", "line": 2, "body": "> 🤖 h\n\nRF8 old"}]),
    # A closing verdict names RF2 without issuing it, so read as an issue it stands in for the thread that never landed.
    ("a closing verdict standing in for a finding that never landed",
     [{"path": "a.rb", "line": 1, "body": "> 🤖 h\n\nRF1 x"},
      {"path": "b.rb", "line": 2, "body": "> 🤖 h\n>\n> via v\n\n::RF2::CLOSED:: The fix closes it."}]),
    ("a not-closed verdict standing in for a finding that never landed",
     [{"path": "a.rb", "line": 1, "body": "> 🤖 h\n\nRF1 x"},
      {"path": "b.rb", "line": 2, "body": "> 🤖 h\n>\n> via v\n\n::RF2::OPEN:: The scenario survives."}]),
]
for name, comments in cases:
    proc = run_verify(payload, comments, name="".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == 2
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

# An id reserved nowhere is an id the next round hands to a different finding.
held_payload = {
    "body": ("> \U0001f916 h\n\nScoped re-review.\n\n```json\n"
             + json.dumps({"gh_solo_held": [held_entry(7)]}, ensure_ascii=False, indent=1)
             + "\n```"),
    "comments": [],
}
proc = run_verify(held_payload, [], [], name="verify-held-missing")
ok = proc.returncode == 2
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a held id in no review body on the pull request  (exit {proc.returncode})")

print("\nverify must pass (exit 0):")
proc = run_verify(payload, [{"path": "a.rb", "line": 1, "body": "> 🤖 h\n\nRF1 x"},
                            {"path": "b.rb", "line": 2, "body": "> 🤖 h\n\nRF2 x"}], name="verify-clean")
ok = proc.returncode == 0
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} every anchor reconciled  (exit {proc.returncode})")

proc = run_verify(held_payload, [], [ledger_review(held_entry(7))], name="verify-held-found")
ok = proc.returncode == 0 and "1 held id(s)" in proc.stdout
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a held id reserved in the record  (exit {proc.returncode})")

SHARED_REPO, SHARED_AT = git_fixture("shared", PRE, BASE, BASE + ["appended"])

print("\nrelease must build (exit 0):")
# After the push each ledger entry becomes the thread it stood in for, under the id it was reserved with rather than a fresh one.
proc, out, replies = run_release([ledger_review(held_entry(7))], [], name="release-one",
                        cwd=str(SHARED_REPO))
ok = proc.returncode == 0 and out.exists()
if ok:
    payload = json.loads(out.read_text(encoding="utf-8"))
    ok = (len(payload["comments"]) == 1
          and "RF7" in payload["comments"][0]["body"]
          and payload["comments"][0]["path"] == FINDING["path"]
          and payload["comments"][0]["line"] == FINDING["line"]
          and FINDING["failure_scenario"] in payload["comments"][0]["body"]
          and payload["comments"][0]["body"].startswith("> \U0001f916")
          and payload.get("event") == "COMMENT")
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a held finding round-trips into a thread under its own id")

# Round one's ledger still lists RF7 when round two runs, and refusing on it would break every round after the first while reposting would duplicate the thread.
proc, out, replies = run_release(
    [ledger_review(held_entry(7)), ledger_review(held_entry(9))],
    [{"body": "> \U0001f916 h\n\nRF7 already a thread"}], name="release-skip",
    cwd=str(SHARED_REPO))
ok = (proc.returncode == 0 and out.exists() and "RF7" in proc.stdout
      and "already threaded" in proc.stdout)
if ok:
    payload = json.loads(out.read_text(encoding="utf-8"))
    ok = len(payload["comments"]) == 1 and "RF9" in payload["comments"][0]["body"]
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} an id already carrying a thread is skipped, not reposted")

# Nothing held is the ordinary answer, and it must not look like a failure or leave a payload to post.
for name, reviews in [("no reviews at all", []),
                      ("reviews with no ledger", [{"body": "> \U0001f916 h\n\nRound one."}]),
                      ("every held id already threaded",
                       [ledger_review(held_entry(7))])]:
    comments = ([{"body": "::RF7:: \U0001f534 high - x"}]
                if name == "every held id already threaded" else [])
    proc, out, replies = run_release(reviews, comments, cwd=str(SHARED_REPO),
                            name="rn-" + "".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == 0 and not out.exists() and "nothing to release" in proc.stdout
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} nothing to release: {name}  (exit {proc.returncode})")

# WHY: counting any mention of an id as a posted thread would drop the held finding silently at exit 0.
proc, out, replies = run_release(
    [ledger_review(held_entry(9))],
    [{"body": "> \U0001f916 h\n\nvia `implement` fix, closing reply\n\n"
              "fix: tighten the guard - closes RF6, and this commit also closes RF9"}],
    name="release-crossref", cwd=str(SHARED_REPO))
ok = proc.returncode == 0 and out.exists() and "already threaded" not in proc.stdout
if ok:
    payload = json.loads(out.read_text(encoding="utf-8"))
    ok = len(payload["comments"]) == 1 and "RF9" in payload["comments"][0]["body"]
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a prose cross-reference does not count as a thread")

# WHY: a reply naming the held id at the start of a line must not read as its thread, or the finding is skipped and merge passes it unthreaded.
proc, out, replies = run_release(
    [ledger_review(held_entry(9))],
    [{"id": 2, "in_reply_to_id": 1,
      "body": "> \U0001f916 h\n\nRF9 is the same problem as this one"}],
    name="release-reply", cwd=str(SHARED_REPO))
ok = proc.returncode == 0 and out.exists() and "already threaded" not in proc.stdout
if ok:
    payload = json.loads(out.read_text(encoding="utf-8"))
    ok = len(payload["comments"]) == 1 and "RF9" in payload["comments"][0]["body"]
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a reply opening a line with the id is not its thread")

# WHY: replaying the stored line would anchor the thread to whatever now sits there, and where the shift moves it out of the diff every later release fails the same way.
repo, at = git_fixture("shift", PRE, BASE, ["new a", "new b", "new c", "new d", "new e", "new f"] + BASE)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at, line=42))], [],
                        name="release-shift", cwd=str(repo))
ok = proc.returncode == 0 and out.exists() and "moved" in proc.stdout
if ok:
    payload = json.loads(out.read_text(encoding="utf-8"))
    ok = len(payload["comments"]) == 1 and payload["comments"][0]["line"] == 48
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a held line six insertions above it releases at 48, not 42"
      f"  (got {json.loads(out.read_text())['comments'][0]['line'] if out.exists() and json.loads(out.read_text())['comments'] else '-'})")

# Nothing before the finding moved, so the number is already right and nothing is reported.
repo, at = git_fixture("tail", PRE, BASE, BASE + ["appended"])
proc, out, replies = run_release([ledger_review(held_entry(9, at=at, line=42))], [],
                        name="release-noshift", cwd=str(repo))
ok = proc.returncode == 0 and out.exists() and "moved" not in proc.stdout
if ok:
    ok = json.loads(out.read_text(encoding="utf-8"))["comments"][0]["line"] == 42
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a change below the finding leaves its line alone")

# WHY: from a subdirectory a repo-relative git diff matches nothing and answers empty at exit 0, indistinguishable from unchanged, so the stale line would go out silently.
repo, at = git_fixture("subdir", PRE, BASE, ["new a", "new b", "new c", "new d", "new e", "new f"] + BASE)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at, line=42))], [],
                        name="release-subdir", cwd=str(repo / "app" / "models"))
ok = proc.returncode == 0 and out.exists()
if ok:
    ok = json.loads(out.read_text(encoding="utf-8"))["comments"][0]["line"] == 48
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} run from a subdirectory, the line still moves to 48")

# WHY: a fused hunk reads the unchanged lines between two fixes as rewritten, so the held line would stay at 10 instead of moving by the two inserted lines.
pre10 = BASE[:9] + ["base 10"] + BASE[10:]
fused = BASE[:4] + ["new 5a", "new 5b", "new 5c"] + BASE[5:14] + ["changed 15"] + BASE[15:]
repo, at = git_fixture("fused-fixes", pre10, BASE, fused, inter_hunk=10)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at, line=10))], [],
                        name="release-fused-fixes", cwd=str(repo))
ok = proc.returncode == 0 and out.exists()
if ok:
    comment = json.loads(out.read_text(encoding="utf-8"))["comments"][0]
    ok = comment["line"] == 12 and "rewrote" not in comment["body"]
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} under diff.interHunkContext, a line between two fixes moves to 12, not rewritten"
      f"  (exit {proc.returncode})")

# WHY: the ledger is judged before the repository check, so a malformed ledger reports its own defect wherever release runs.
proc, out, replies = run_release([ledger_review(held_entry(9))], [], name="release-norepo",
                        cwd=str(work))
ok = proc.returncode == 1 and not out.exists() and "git repository" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} outside a repository, release refuses  (exit {proc.returncode})")
proc, out, replies = run_release([ledger_review(held_entry(9, finding=None))], [],
                        name="release-norepo-malformed", cwd=str(work))
ok = proc.returncode == 2 and not out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a malformed ledger outside a repository is still exit 2"
      f"  (exit {proc.returncode})")

print("\nrelease must thread a rewritten line on what replaced it (exit 0):")
# The thread goes on the replacement because a held finding the round fixes usually has that very line rewritten.
rewritten = ["new a", "new b", "new c"] + BASE[:41] + ["rewritten one", "rewritten two"] + BASE[42:]
repo, at = git_fixture("rewrite", PRE, BASE, rewritten)
proc, out, replies = run_release(
    [ledger_review(held_entry(9, at=at, line=42)),
     followup_review(*({"rf": 9, "kind": k, "text": k} for k in ("plan", "result", "verdict")))],
    [], name="release-rewritten", cwd=str(repo))
ok = proc.returncode == 0 and out.exists() and replies.exists() and "RF9" in proc.stdout
if ok:
    comment = json.loads(out.read_text(encoding="utf-8"))["comments"][0]
    plan = json.loads(replies.read_text(encoding="utf-8"))
    ok = (comment["line"] == 45 and comment["body"].startswith("> \U0001f916")
          and "::RF9:: " in comment["body"] and "rewrote" in comment["body"]
          and f"{FINDING['path']}:42" in comment["body"]
          # Its plan, result and verdict follow it onto the replacement line.
          and len(plan) == 1 and plan[0]["rf"] == 9 and len(plan[0]["bodies"]) == 3)
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} the fixes rewrote the line, so the thread opens on its replacement")

# A held line deep inside a block the fixes shrank lands on the block's last line, never past it.
shrunk = BASE[:39] + ["block one", "block two"] + BASE[44:]
repo, at = git_fixture("shrink", PRE, BASE, shrunk)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at, line=43))], [],
                        name="release-shrunk", cwd=str(repo))
ok = proc.returncode == 0 and out.exists()
if ok:
    ok = json.loads(out.read_text(encoding="utf-8"))["comments"][0]["line"] == 41
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a line inside a shrunk block lands on the block's last line")

print("\nrelease must name what it cannot thread (exit 2):")
# An `at` the repository does not hold is reported rather than read as no change, which would replay the stale number silently.
repo, _ = git_fixture("unknown", PRE, BASE, BASE + ["appended"])
proc, out, replies = run_release([ledger_review(held_entry(9, at="deadbee", line=42))], [],
                        name="release-unknown-at", cwd=str(repo))
ok = proc.returncode == 2 and not out.exists() and "RF9" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} an anchor head git does not have  (exit {proc.returncode})")

# The fixes deleted the line and wrote nothing in its place, so no line of the pull request answers for it.
deleted = BASE[:41] + BASE[42:]
repo, at = git_fixture("delete", PRE, BASE, deleted)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at, line=42))], [],
                        name="release-deleted", cwd=str(repo))
ok = proc.returncode == 2 and not out.exists() and "RF9" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a deleted line with no replacement  (exit {proc.returncode})")

# A held line the fixes only moved, or never touched, can sit outside the pull request's diff as well as a rewritten one, and GitHub refuses that anchor the same way.
repo5, at5 = git_fixture("outside-moved", BASE, BASE + ["appended"],
                         ["new a", "new b", "new c", "new d", "new e", "new f"] + BASE + ["appended"])
proc, out, replies = run_release([ledger_review(held_entry(9, at=at5, line=42))], [],
                        name="release-outside-moved", cwd=str(repo5))
ok = proc.returncode == 2 and not out.exists() and "RF9" in proc.stderr and "outside the diff" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a moved line outside the diff  (exit {proc.returncode})")
repo6, at6 = git_fixture("outside-unchanged", BASE, BASE + ["appended"], BASE + ["appended", "more"])
proc, out, replies = run_release([ledger_review(held_entry(9, at=at6, line=42))], [],
                        name="release-outside-unchanged", cwd=str(repo6))
ok = proc.returncode == 2 and not out.exists() and "RF9" in proc.stderr and "outside the diff" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} an untouched line outside the diff  (exit {proc.returncode})")
# WHY: a fused hunk shows the lines between two of the pull request's changes, which GitHub's diff does not, so GitHub would refuse the anchor with a 422.
pr_gap = BASE[:29] + ["base 30"] + BASE[30:44] + ["base 45"] + BASE[45:]
repo9, at9 = git_fixture("fused-pr", pr_gap, BASE, BASE + ["appended"], inter_hunk=10)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at9, line=38))], [],
                        name="release-fused-pr", cwd=str(repo9))
ok = proc.returncode == 2 and not out.exists() and "RF9" in proc.stderr and "outside the diff" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} under diff.interHunkContext, a line between two hunks is outside the diff"
      f"  (exit {proc.returncode})")

# A LEFT anchor counts base lines, which no fix can move, and GitHub shows it only where the diff deletes or surrounds it.
repo7, at7 = git_fixture("left", BASE, BASE[:19] + BASE[40:], BASE[:19] + BASE[40:] + ["appended"])
proc, out, replies = run_release([ledger_review(held_entry(9, at=at7, line=30, side="LEFT"))], [],
                        name="release-left", cwd=str(repo7))
ok = proc.returncode == 0 and out.exists()
if ok:
    comment = json.loads(out.read_text(encoding="utf-8"))["comments"][0]
    ok = comment["line"] == 30 and comment["side"] == "LEFT"
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a LEFT line inside a deleted block threads at its base number  (exit {proc.returncode})")
proc, out, replies = run_release([ledger_review(held_entry(9, at=at7, line=10, side="LEFT"))], [],
                        name="release-left-outside", cwd=str(repo7))
ok = proc.returncode == 2 and not out.exists() and "RF9" in proc.stderr and "outside the diff" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a LEFT line the diff does not show  (exit {proc.returncode})")

# An added file has no base side, which is the reason to name rather than "outside the diff", and its entry must not cost the sound one its thread.
repo8, at8 = git_fixture("added", PRE, BASE, BASE + ["appended"])
(repo8 / "docs").mkdir()
(repo8 / "docs" / "a plan.md").write_text("".join(f"plan {n}\n" for n in range(1, 11)), encoding="utf-8")
for args in (["add", "-A"], ["commit", "-q", "-m", "add"]):
    subprocess.run(["git", *args], cwd=repo8, env=GIT_ENV, check=True, capture_output=True)
proc, out, replies = run_release(
    [ledger_review(held_entry(9, at=at8, path="docs/a plan.md", line=5, side="LEFT"),
                   held_entry(10, at=at8, line=42))], [],
    name="release-added-left", cwd=str(repo8), base="HEAD~3")
ok = (proc.returncode == 2 and out.exists() and "RF9" in proc.stderr
      and "the pull request adds" in proc.stderr)
if ok:
    comments = json.loads(out.read_text(encoding="utf-8"))["comments"]
    ok = len(comments) == 1 and "::RF10:: " in comments[0]["body"]
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a LEFT entry on an added file is named for that, beside a sound one"
      f"  (exit {proc.returncode})")

# A replacement that restores the base's own text is outside the pull request's diff, where GitHub refuses the anchor and sinks the whole atomic post.
restored_branch = BASE[:41] + ["branch text"] + BASE[42:]
repo3, at3 = git_fixture("restore", BASE, restored_branch, BASE)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at3, line=42))], [],
                        name="release-restored", cwd=str(repo3), base="HEAD~2")
ok = proc.returncode == 2 and not out.exists() and "RF9" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a rewrite back to the base's text is outside the diff"
      f"  (exit {proc.returncode})")

# A restored line beside a change the branch keeps is a context line of the diff, which GitHub shows and lets a thread anchor to.
kept_branch = BASE[:39] + ["kept change"] + BASE[40:41] + ["branch text"] + BASE[42:]
kept_fix = BASE[:39] + ["kept change"] + BASE[40:]
repo4, at4 = git_fixture("restore-kept", BASE, kept_branch, kept_fix)
proc, out, replies = run_release([ledger_review(held_entry(9, at=at4, line=42))], [],
                        name="release-restored-kept", cwd=str(repo4), base="HEAD~2")
ok = proc.returncode == 0 and out.exists()
if ok:
    ok = json.loads(out.read_text(encoding="utf-8"))["comments"][0]["line"] == 42
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a rewrite back to the base's text beside a kept change"
      f" is threaded on the context line  (exit {proc.returncode})")

# One unthreadable entry must not cost the others their threads.
repo, at = git_fixture("mixed", BASE[:9] + ["base 10"] + BASE[10:41] + ["base 42"] + BASE[42:],
                       BASE, deleted)
proc, out, replies = run_release(
    [ledger_review(held_entry(8, at=at, line=10), held_entry(9, at=at, line=42))], [],
    name="release-mixed", cwd=str(repo))
ok = proc.returncode == 2 and out.exists() and "RF9" in proc.stderr
if ok:
    comments = json.loads(out.read_text(encoding="utf-8"))["comments"]
    ok = len(comments) == 1 and "::RF8:: " in comments[0]["body"]
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} the threadable entry is still written beside the one that is not"
      f"  (exit {proc.returncode})")

print("\nunthreaded must find a reserved id with no thread:")
# The thread gate reads threads alone, so this read is what catches an id reserved in a ledger and never threaded.
for name, reviews, comments, want in [
    ("a reserved id with no thread", [ledger_review(held_entry(7))], [], 2),
    ("a reserved id named only in prose", [ledger_review(held_entry(7))],
     [{"body": "> \U0001f916 h\n\nfix: tighten the guard - closes RF7"}], 2),
    ("every reserved id threaded", [ledger_review(held_entry(7))],
     [{"body": "> \U0001f916 h\n\n::RF7:: \U0001f534 high - x"}], 0),
    ("a reply opening a line with the id", [ledger_review(held_entry(7))],
     [{"id": 2, "in_reply_to_id": 1, "body": "RF7 is the same problem as this one"}], 2),
    ("nothing reserved", [{"body": "> \U0001f916 h\n\nRound one."}], [], 0),
]:
    proc = run_unthreaded(reviews, comments,
                          name="ut-" + "".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == want and ((want == 2) == ("RF7" in proc.stderr))
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode}, want {want})")

# The plan, the result and the verdict stay separate so a released thread collects the same reply-per-step shape a threaded finding does.
FU = [{"rf": 9, "kind": "verdict", "closed": True, "text": "The guard now fires."},
      {"rf": 9, "kind": "plan", "text": "Tighten the guard in `unpushed_paths`."},
      {"rf": 9, "kind": "result", "text": "Closed by `fix: tighten the guard (#8)`."}]
proc, out, replies = run_release(
    [ledger_review(held_entry(9)), followup_review(*FU)], [],
    name="release-followups", cwd=str(SHARED_REPO))
ok = proc.returncode == 0 and out.exists() and replies.exists()
if ok:
    plan = json.loads(replies.read_text(encoding="utf-8"))
    bodies = plan[0]["bodies"] if plan else []
    ok = (len(plan) == 1 and plan[0]["rf"] == 9 and len(bodies) == 3
          # The order the round produced them, never the order they sit in the ledger.
          and "released fix plan" in bodies[0]
          and "released fix result" in bodies[1]
          and "released re-review verdict" in bodies[2]
          and all(b.startswith("> \U0001f916") for b in bodies)
          and "Tighten the guard" not in json.loads(out.read_text())["comments"][0]["body"])
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a released thread's replies stay separate and in order")

# The held route renders through the same function as the direct one, and a ledger an older version posted has no `closed`, so it is copied rather than refused or marked twice.
for name, verdict, want, unwanted in [
    ("a released closed verdict opens with its marker",
     {"rf": 9, "kind": "verdict", "closed": True, "text": "The guard now fires."},
     "\n\n::RF9::CLOSED:: The guard now fires.", "::OPEN::"),
    ("a released not-closed verdict opens with its own marker",
     {"rf": 9, "kind": "verdict", "closed": False, "text": "The guard still misses a rename."},
     "\n\n::RF9::OPEN:: The guard still misses a rename.", "CLOSED"),
    ("a legacy verdict with no closed flag is copied as it stands",
     {"rf": 9, "kind": "verdict", "text": "::RF9::CLOSED:: Posted by an older version."},
     "\n\n::RF9::CLOSED:: Posted by an older version.", "::RF9::CLOSED:: ::RF9::CLOSED::"),
]:
    proc, out, replies = run_release(
        [ledger_review(held_entry(9)), followup_review(verdict)], [],
        name="rv-" + "".join(c if c.isalnum() else "-" for c in name), cwd=str(SHARED_REPO))
    ok = proc.returncode == 0 and replies.exists()
    if ok:
        plan = json.loads(replies.read_text(encoding="utf-8"))
        body = plan[0]["bodies"][0] if plan and plan[0]["bodies"] else ""
        ok = want in body and unwanted not in body and body.count("::RF9::") == 1
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

proc, out, replies = run_release([ledger_review(held_entry(9))], [],
                                 name="release-nofollowup", cwd=str(SHARED_REPO))
ok = (proc.returncode == 0 and out.exists() and replies.exists()
      and json.loads(replies.read_text(encoding="utf-8")) == []
      and "no follow-up recorded for RF9" in proc.stdout)
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a held finding with no follow-up says so")

print("\nfollowup must build (exit 0):")
proc, out = run_followup(FU, name="fu-ok")
ok = proc.returncode == 0 and out.exists()
if ok:
    payload = json.loads(out.read_text(encoding="utf-8"))
    ok = ("gh_solo_held_followup" in payload["body"] and "::RF9:: plan" in payload["body"]
          and payload["body"].startswith("> \U0001f916") and payload.get("event") == "COMMENT"
          and "comments" not in payload)
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a Review carrying the ledger and no inline comments")

proc, out = run_followup([{"rf": 9, "kind": "verdict", "closed": True,
                           "text": "The entry `::RF4::CLOSED:: x` now exits 2."}], name="fu-other-id")
ok = proc.returncode == 0 and out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a verdict quoting another finding's marker  (exit {proc.returncode})")

print("\nfollowup must refuse (exit 2):")
for name, entries in [
    ("a kind outside plan/result/verdict", [{"rf": 9, "kind": "note", "text": "x"}]),
    ("an entry with no id", [{"kind": "plan", "text": "x"}]),
    ("an entry with empty text", [{"rf": 9, "kind": "plan", "text": "  "}]),
    # A suggestion fence renders a button that commits straight to the branch, and a released reply is no different.
    ("a suggestion fence", [{"rf": 9, "kind": "plan", "text": "```suggestion\nx = 1\n```"}]),
    # Without the flag the released verdict can only be the prose that was typed, which is the ambiguity this flag ends.
    ("a verdict with no closed flag", [{"rf": 9, "kind": "verdict", "text": "x"}]),
    ("a verdict whose closed is not a boolean",
     [{"rf": 9, "kind": "verdict", "closed": "yes", "text": "x"}]),
    ("a flagged verdict whose text carries a marker",
     [{"rf": 9, "kind": "verdict", "closed": False, "text": "::RF9::CLOSED:: The guard still misses a rename."}]),
]:
    proc, out = run_followup(entries, name="fur-" + "".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == 2 and not out.exists()
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\nrelease must refuse (exit 2):")
cases = [
    # A ledger entry that lost its text or its scenario cannot become a thread and must not half-post.
    ("a ledger entry missing its finding text",
     [ledger_review(held_entry(7, finding=None))], []),
    ("a ledger entry missing its anchor", [ledger_review(held_entry(7, line=None))], []),
    ("a ledger entry with no id", [ledger_review({k: FINDING[k] for k in FINDING})], []),
    # Two ledgers naming one id mean an id was reissued, and posting both threads would hide that.
    ("one id held twice", [ledger_review(held_entry(7)), ledger_review(held_entry(7))], []),
]
for name, reviews, comments in cases:
    proc, out, replies = run_release(reviews, comments,
                            name="rr-" + "".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == 2 and not out.exists()
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

proc, out, replies = run_release([ledger_review(held_entry(7))], [],
                        disclaimer=bad_disclaimer, name="release-bad-disclaimer")
ok = proc.returncode == 2 and not out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} disclaimer without the emoji prefix  (exit {proc.returncode})")

print("\nhighest-id must print (exit 0):")
# A wrong answer here reissues an id already on the pull request.
cases = [
    ("an empty listing, a pull request with no comments at all", [], "0"),
    ("comments carrying no id, a plan discussion before any round",
     [{"body": "> 🤖 h\n\nthis line reads oddly"}], "0"),
    ("one round", [{"body": "> 🤖 h\n\nRF1 x"}, {"body": "> 🤖 h\n\nRF2 x"}], "2"),
    # A reply can be older than the finding above it, so a reader taking the last id rather than the maximum passes every other case and fails this one.
    ("ids out of order", [{"body": "::RF9:: x"}, {"body": "::RF3:: x"}, {"body": "::RF7:: x"}], "9"),
    # A single `re.search` reads only the first id in a body and would print 4 here.
    ("several ids one post issues", [{"body": "::RF4:: and ::RF11:: both close"}], "11"),
    # A body naming an id in prose issues nothing, so an explanation of the flow does not raise the counter.
    ("an id named in prose is not an issued id",
     [{"body": "> h\n\nit gets a number, say RF7, and goes in the summary"}], "0"),
    # A legacy finding post's line-opening id still counts, because under-reading would reissue a live id.
    ("a legacy finding post still counts", [{"body": "> h\n\nRF6 \U0001f534 high - x"}], "6"),
    ("a bare RF with no number", [{"body": "the RF ids restart"}], "0"),
    # Without the word boundary PERF123 reads as RF123 and the next round starts at 124.
    ("PERF123 is not an id", [{"body": "PERF123 regressed"}, {"body": "RF2 x"}], "2"),
    ("a comment with no body field at all", [{"path": "a.rb", "line": 1}], "0"),
    # A closing verdict issues nothing, so even one naming an id above every issued one leaves the answer where it was.
    ("a closing verdict is not an issued id",
     [{"body": "> 🤖 h\n\n::RF2:: x"}, {"body": "> 🤖 h\n\n::RF5::CLOSED:: The fix closes it."}], "2"),
    ("a not-closed verdict is not an issued id",
     [{"body": "> 🤖 h\n\n::RF2:: x"}, {"body": "> 🤖 h\n\n::RF5::OPEN:: The scenario survives."}], "2"),
]
for name, comments, want in cases:
    proc = run_highest(comments, name="hi-" + "".join(c if c.isalnum() else "-" for c in name))
    got = proc.stdout.strip()
    ok = proc.returncode == 0 and got == want
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (want {want}, got {got or '-'}, exit {proc.returncode})")

# Read from the comments alone these answer too low and the next round reissues a reserved id.
cases = [
    ("a held id in a review body and no threads at all", [], [ledger_review(held_entry(7))], "7"),
    ("a review body's id above every threaded one",
     [{"body": "RF2 x"}], [ledger_review(held_entry(5))], "5"),
    ("a threaded id above every held one",
     [{"body": "RF9 x"}], [ledger_review(held_entry(5))], "9"),
    ("a review body that is not a ledger still counts its ids",
     [], [{"body": "> \U0001f916 h\n\n- ::RF4:: \U0001f7e1 medium a.rb:1"}], "4"),
    ("reviews with empty bodies", [{"body": "::RF1:: x"}], [{"body": ""}], "1"),
]
for name, comments, reviews, want in cases:
    proc = run_highest(comments, reviews,
                       name="hir2-" + "".join(c if c.isalnum() else "-" for c in name))
    got = proc.stdout.strip()
    ok = proc.returncode == 0 and got == want
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (want {want}, got {got or '-'}, exit {proc.returncode})")

print("\nhighest-id must refuse (exit 1):")
# Handed the `--slurp` array-of-arrays, no body is found and the answer is a silent 0 that looks like a first round.
cases = [
    ("an object rather than an array", {"body": "RF3 x"}),
    ("the array-of-arrays --slurp writes", [[{"body": "RF3 x"}]]),
]
for name, comments in cases:
    proc = run_highest(comments, name="hir-" + "".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == 1
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} comments: {name}  (exit {proc.returncode})")

# Found empty it would answer as though no id had ever been reserved.
for name, reviews in [("an object rather than an array", {"body": "RF3 x"}),
                      ("the array-of-arrays --slurp writes", [[{"body": "RF3 x"}]])]:
    proc = run_highest([], reviews,
                       name="hirr-" + "".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == 1
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} reviews: {name}  (exit {proc.returncode})")

print("\npasses must count (exit 0):")
# A reader matching the record's prose would answer 0 the first time that sentence was reworded, and a cap that stops binding fails nothing.
cases = [
    ("a pull request with no reviews at all", [], "0"),
    ("one full pass", [pass_review()], "1"),
    ("two full passes and a discarded one", [pass_review()] * 3, "3"),
    ("a re-review record carries no marker and is not a pass",
     [pass_review(), pass_review(marker=False)], "1"),
    ("a round predating the marker counts as zero", [{"body": "> \U0001f916 h\n\nRound record."}], "0"),
    ("a review with no body field at all", [{"state": "COMMENTED"}], "0"),
]
for name, reviews, want in cases:
    proc = run_passes(reviews, name="pc-" + "".join(c if c.isalnum() else "-" for c in name))
    got = proc.stdout.strip()
    ok = proc.returncode == 0 and got == want
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (want {want}, got {got or '-'}, exit {proc.returncode})")

print("\npasses must refuse (exit 1):")
# Found empty this one answers 0, and a cap told no pass has run lets every pass through.
for name, reviews in [("an object rather than an array", {"body": "x"}),
                      ("the array-of-arrays --slurp writes", [[pass_review()]])]:
    proc = run_passes(reviews, name="pcr-" + "".join(c if c.isalnum() else "-" for c in name))
    ok = proc.returncode == 1
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print("\ndiscard must build a countable record (exit 0):")
proc, out = run_discard(why="the post refused with 422", name="dc-ok")
ok = proc.returncode == 0 and out.exists()
if ok:
    payload = json.loads(out.read_text(encoding="utf-8"))
    body = payload["body"]
    ok = (payload["event"] == "COMMENT" and "comments" not in payload
          and body.startswith("> \U0001f916") and "::gh-solo-pass::" in body
          and PIN in body and "422" in body)
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a discarded pass lands as a review with no threads"
      f"  (exit {proc.returncode})")

# A record `passes` cannot count is a pass that was spent and never charged.
if out.exists():
    proc2 = run_passes([json.loads(out.read_text(encoding="utf-8"))], name="dc-count")
    ok = proc2.returncode == 0 and proc2.stdout.strip() == "1"
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} and passes counts it  (got {proc2.stdout.strip() or '-'})")

print("\ndiscard must refuse (exit 2):")
proc, out = run_discard(disclaimer=bad_disclaimer, name="dc-bad")
# The stderr text is what proves this refusal, rather than another check's, fired.
ok = proc.returncode == 2 and not out.exists() and "disclaimer" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a disclaimer without the emoji prefix  (exit {proc.returncode})")

print("\na finding on the plan file gets no thread and no id (exit 0):")
# WHY: the plan finding takes index 1, so a build that still numbered it would give the ordinary finding RF2 rather than RF1.
PLAN_FINDING = {**FINDING, "index": 1, "path": PLAN, "line": 3, "axis": "standards",
                "severity": "medium", "finding": "The gate named here is the wrong one.",
                "failure_scenario": "The round audits a gate nobody runs."}
PLAN_REVIEW = mutate(REVIEW, findings=[PLAN_FINDING, {**FINDING, "index": 2}])


def plan_record(proc, out):
    if proc.returncode != 0 or not out.exists():
        return None
    return json.loads(out.read_text(encoding="utf-8"))


payload = plan_record(*run_build(PLAN_REVIEW, name="plan-beside-ordinary"))
ok = (payload is not None
      and [c["path"] for c in payload["comments"]] == [FINDING["path"]]
      and payload["comments"][0]["body"].count("::RF1::") == 1
      and "::RF2::" not in payload["body"]
      and "## Not posted: on the plan file" in payload["body"]
      and PLAN_FINDING["finding"] in payload["body"]
      and PLAN_FINDING["failure_scenario"] in payload["body"])
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a plan finding beside an ordinary one: only RF1 threads, the plan one is named")

# WHY: The plan is an added file, so a LEFT finding on it, or one off its hunks, refuses the whole round unless it leaves first.
for name, changes in [("a LEFT plan finding", {"side": "LEFT"}),
                      ("a plan finding off its hunks", {"line": 99})]:
    slug = "plan-" + "".join(c if c.isalnum() else "-" for c in name)
    data = mutate(REVIEW, findings=[{**PLAN_FINDING, **changes}])
    proc, out = run_build(data, name=slug, added_paths=PLAN + "\0")
    payload = plan_record(proc, out)
    ok = payload is not None and payload["comments"] == [] and PLAN_FINDING["finding"] in payload["body"]
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name} builds rather than refuses  (exit {proc.returncode})")

PLAN_UNPUSHED = f"""diff --git a/{PLAN} b/{PLAN}
index 7777777..8888888 100644
--- a/{PLAN}
+++ b/{PLAN}
@@ -3,0 +4 @@
+## Settled
"""
proc, out = run_build(mutate(RERdefault, findings=[PLAN_FINDING]), name="plan-rereview",
                      diff=PLAN_UNPUSHED)
payload = plan_record(proc, out)
ok = (payload is not None and payload["comments"] == []
      and "gh_solo_held" not in payload["body"]
      and PLAN_FINDING["finding"] in payload["body"])
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a re-review drops a plan finding the unpushed fixes touch, rather than holding it"
      f"  (exit {proc.returncode})")

# WHY: A legacy id opens a line with `RF7 `, so reviewer text copied in whole must not leave one at a line start.
legacy = mutate(REVIEW, findings=[{**PLAN_FINDING, "finding": "Look again.\nRF7 named this gate."},
                                  {**FINDING, "index": 2}])
payload = plan_record(*run_build(legacy, name="plan-legacy-text"))
ok = payload is not None
if ok:
    proc = run_highest([{"body": c["body"]} for c in payload["comments"]],
                       [{"body": payload["body"]}], name="plan-legacy-highest")
    ok = proc.returncode == 0 and proc.stdout.strip() == "1"
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a dropped finding's text opening a line with RF7 leaves highest-id at 1")

print("\na plan file the diff does not show is refused (exit 2):")
# WHY: A wrong path would let every plan finding through as a thread, which is the whole defect.
proc, out = run_build(PLAN_REVIEW, name="plan-not-shown", plan_file="docs/plans/nope.md")
ok = proc.returncode == 2 and "--plan-file" in proc.stderr and not out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a --plan-file the pull request's diff does not show  (exit {proc.returncode})")

print("\nan unusable invocation is exit 1, never a refusal (exit 1):")
proc, out = run_build(REVIEW, name="no-plan-file", plan_file=None)
ok = proc.returncode == 1 and "--plan-file" in proc.stderr and not out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a build missing --plan-file  (exit {proc.returncode})")
# argparse exits 2 on its own, which merge and resolve read as a gate's refusal with no ids behind it.
proc = subprocess.run(["python3", script, "unthreaded", "--comments", str(work / "none.json")],
                      capture_output=True, text=True)
ok = proc.returncode == 1 and "--reviews" in proc.stderr
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a missing --reviews  (exit {proc.returncode})")
proc, out = run_build(REVIEW, name="no-added-paths", added_paths=None)
ok = proc.returncode == 1 and "--added-paths" in proc.stderr and not out.exists()
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} a build missing --added-paths  (exit {proc.returncode})")
for name, data, diff in [("a review build missing --pr-diff", REVIEW, None),
                         ("a re-review build missing --pr-diff", RERdefault, GROUP_DIFF)]:
    slug = "npd-" + "".join(c if c.isalnum() else "-" for c in name)
    proc, out = run_build(data, name=slug, diff=diff, pr_diff=None)
    ok = proc.returncode == 1 and "--pr-diff" in proc.stderr and not out.exists()
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")
proc = subprocess.run(["python3", script, "nosuch"], capture_output=True, text=True)
ok = proc.returncode == 1
fails += not ok
print(f"  {'ok  ' if ok else 'FAIL'} an unknown subcommand  (exit {proc.returncode})")

print("\nthe marker belongs to the full pass alone (exit 0):")
# Marking a re-review as a pass would charge a round three passes for one reading of the branch.
for name, data, want in [("a review pass writes the marker", REVIEW, True),
                         ("a re-review does not", RERdefault, False)]:
    slug = "pm-" + "".join(c if c.isalnum() else "-" for c in name)
    diff = GROUP_DIFF if data.get("pass") == "re-review" else None
    proc, out = run_build(data, continue_from=3, name=slug, diff=diff)
    ok = proc.returncode == 0 and out.exists()
    if ok:
        body = json.loads(out.read_text(encoding="utf-8"))["body"]
        ok = ("::gh-solo-pass::" in body) == want
    fails += not ok
    print(f"  {'ok  ' if ok else 'FAIL'} {name}  (exit {proc.returncode})")

print(f"\n{fails} failure(s)")
sys.exit(1 if fails else 0)
PY
