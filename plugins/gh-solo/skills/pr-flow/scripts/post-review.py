#!/usr/bin/env python3
"""Build and reconcile the one API call that lands a review round on a pull request.

The pr-flow review, resolve and merge workflows run these subcommands, and `post-review.py <subcommand> --help` lists its arguments.

Example:
    post-review.py highest-id --comments comments.json --reviews reviews.json

Exit status: 0 all checks passed, 2 a check failed, 1 the arguments or the files were unusable.
"""

from __future__ import annotations

import argparse
import codecs
import json
import re
import subprocess
import sys
from pathlib import Path

SEVERITIES = {"high": "🔴", "medium": "🟡", "low": "🔵"}
AXES = ("standards", "spec")
SIDES = ("RIGHT", "LEFT")
PASSES = ("review", "re-review")
DISCLAIMER_PREFIX = "> 🤖"
SUGGESTION_FENCE = "```suggestion"
# An issued id is delimited with `::` so prose can name one without being counted, `::` rather than brackets because `[RF8]` is markdown link syntax, and a verdict's `::RF3::CLOSED::` or `::RF3::OPEN::` is skipped because it names an id rather than issuing one.
ID_PATTERN = r"::RF(\d+)::(?!(?:CLOSED|OPEN)::)"
# The script renders a verdict's marker itself, so one for the same id typed into its text would stack a second state under the first; another id's marker is a quote, which resolve-closed never reads as this thread's verdict.
VERDICT_MARKER = r"::RF{rf}::(?:CLOSED|OPEN)::"
# A legacy finding post opened a line with the bare id, and under-reading it would hand a live id to a second finding.
LEGACY_PATTERN = r"^RF(\d+) "
# A legacy post put bare ids mid-line too, so an ignored one is reported rather than silently dropped.
BARE_PATTERN = r"\bRF(\d+)\b"
# A sentinel inside the object tells this flow's ledger from any other ```json fence, where a heading above it would not survive an edit.
HELD_KEY = "gh_solo_held"
# A posted Review is never rewritten, so the follow-ups go in a second Review that `release` merges, and `passes` counts a marker rather than prose that gets reworded.
PASS_MARKER = "::gh-solo-pass::"
FOLLOWUP_KEY = "gh_solo_held_followup"
FOLLOWUP_KINDS = ("plan", "result", "verdict")
# git quotes each side of a `diff --git` line on its own, and a quoted side runs to the first `"` no backslash escapes.
QUOTED = r'"(?:[^"\\]|\\.)*"'

FINDING_FIELDS = (
    "index",
    "axis",
    "severity",
    "path",
    "line",
    "side",
    "failure_scenario",
    "finding",
    "needs_owner",
)
HELD_FIELDS = FINDING_FIELDS + ("rf", "at")


def load_json(path: Path, what: str) -> object:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError:
        sys.exit(f"post-review: {what} not found: {path}")
    except json.JSONDecodeError as exc:
        sys.exit(f"post-review: {what} is not valid JSON: {path}: {exc}")


def rf_ids(body: str) -> list[int]:
    """Delimited ids anywhere plus a legacy post's line-opening bare id, because a bare id elsewhere is prose naming a finding rather than a post issuing one."""
    found = [int(n) for n in re.findall(ID_PATTERN, body)]
    found += [int(m.group(1)) for m in re.finditer(LEGACY_PATTERN, body, re.M)]
    return found


def rf_id(body: str) -> int | None:
    found = rf_ids(body)
    return found[0] if found else None


def ignored_bare_ids(body: str) -> list[int]:
    counted = set(rf_ids(body))
    return sorted({int(n) for n in re.findall(BARE_PATTERN, body)} - counted)


def check_finding(finding: object, position: int, problems: list[str]) -> None:
    where = f"findings[{position}]"
    if not isinstance(finding, dict):
        problems.append(f"{where} is not an object")
        return

    for field in FINDING_FIELDS:
        if field not in finding:
            problems.append(f"{where} has no {field}")

    index = finding.get("index")
    if not isinstance(index, int) or isinstance(index, bool) or index < 1:
        problems.append(f"{where} index is not a positive integer: {index!r}")

    axis = finding.get("axis")
    if axis not in AXES:
        problems.append(f"{where} axis is not one of {'/'.join(AXES)}: {axis!r}")

    severity = finding.get("severity")
    if severity not in SEVERITIES:
        problems.append(
            f"{where} severity is not one of {'/'.join(SEVERITIES)}: {severity!r}"
        )

    path = finding.get("path")
    if not isinstance(path, str) or not path.strip():
        problems.append(f"{where} path is empty or not a string: {path!r}")

    line = finding.get("line")
    if not isinstance(line, int) or isinstance(line, bool) or line < 1:
        problems.append(f"{where} line is not a positive integer: {line!r}")

    side = finding.get("side")
    if side not in SIDES:
        problems.append(f"{where} side is not RIGHT or LEFT: {side!r}")

    for field in ("failure_scenario", "finding"):
        value = finding.get(field)
        if not isinstance(value, str) or not value.strip():
            problems.append(f"{where} {field} is empty or not a string")

    if not isinstance(finding.get("needs_owner"), bool):
        problems.append(
            f"{where} needs_owner is not true or false: {finding.get('needs_owner')!r}"
        )

    for field in ("finding", "failure_scenario"):
        value = finding.get(field)
        if isinstance(value, str) and SUGGESTION_FENCE in value:
            problems.append(
                f"{where} {field} carries a {SUGGESTION_FENCE} fence, which renders a "
                "button that commits straight to the branch"
            )


def check_verdict(verdict: object, position: int, problems: list[str]) -> None:
    where = f"verdicts[{position}]"
    if not isinstance(verdict, dict):
        problems.append(f"{where} is not an object")
        return

    rf = verdict.get("rf")
    if not isinstance(rf, int) or isinstance(rf, bool) or rf < 1:
        problems.append(f"{where} rf is not a positive integer: {rf!r}")

    if not isinstance(verdict.get("closed"), bool):
        problems.append(f"{where} closed is not true or false: {verdict.get('closed')!r}")

    why = verdict.get("why")
    if not isinstance(why, str) or not why.strip():
        problems.append(f"{where} why is empty, so the verdict cannot be checked")
    elif SUGGESTION_FENCE in why:
        problems.append(f"{where} why carries a {SUGGESTION_FENCE} fence")
    elif isinstance(rf, int) and re.search(VERDICT_MARKER.format(rf=rf), why):
        problems.append(f"{where} why carries its own verdict marker, which the script renders itself")


def check_indices(findings: list[object], problems: list[str]) -> None:
    indices = [
        f["index"]
        for f in findings
        if isinstance(f, dict) and isinstance(f.get("index"), int)
    ]
    if len(set(indices)) != len(indices):
        problems.append("findings repeat a local index, so two findings cannot be told apart")
    if indices and sorted(indices) != list(range(1, len(indices) + 1)):
        problems.append(
            f"findings indices are not 1..{len(indices)} with no gaps: {sorted(indices)} - "
            "a gap means a finding went missing between writing the file and posting it"
        )


def unpushed_paths(text: str, problems: list[str]) -> set[str]:
    """Held-or-not is decided per file rather than per hunk, because an unpushed commit inserting lines anywhere above a finding shifts its line."""
    paths: set[str] = set()
    saw_header = False
    for line in text.splitlines():
        # `diff --git` is read rather than the `---`/`+++` pair, which a pure rename, a mode-only change and a binary file all lack.
        # WHY: a bare side never holds `"`, since git quotes any name that does, so it cannot end inside a quoted side's ` b/`.
        match = re.match(rf'diff --git ({QUOTED}|a/[^"]*) ({QUOTED}|b/.*)$', line)
        if match:
            saw_header = True
            names = (header_path(match.group(1), "a/"), header_path(match.group(2), "b/"))
            paths.update(name for name in names if name)
            continue
        if line.startswith("--- ") or line.startswith("+++ "):
            saw_header = True
            name = unquote(line[4:].strip())
            if name == "/dev/null":
                continue
            if name.startswith(("a/", "b/")):
                name = name[2:]
            if name:
                paths.add(name)
    if text.strip() and not saw_header:
        problems.append(
            "the unpushed diff has content but no `diff --git` or ---/+++ file header, so "
            "nothing could be held; it is not the output of `git diff`"
        )
    return paths


def shift_line(diff_text: str, line: int) -> tuple[int, bool] | None:
    """The line now, and whether the fixes rewrote it; `None` where they deleted it and wrote nothing in its place."""
    offset = 0
    for match in re.finditer(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@", diff_text, re.M):
        old_start = int(match.group(1))
        old_len = 1 if match.group(2) is None else int(match.group(2))
        new_start = int(match.group(3))
        new_len = 1 if match.group(4) is None else int(match.group(4))
        # `-a,0` is a pure insertion *after* old line a, so it never covers a line itself.
        if old_len == 0:
            if old_start < line:
                offset += new_len
        elif old_start + old_len <= line:
            offset += new_len - old_len
        elif old_start <= line:
            if new_len == 0:
                return None
            # The replacement is where the fix that answered the finding now sits, and clamping keeps a line from a shrunk block inside it.
            return new_start + min(line - old_start, new_len - 1), True
    return line + offset, False


def repo_root() -> str | None:
    proc = subprocess.run(
        ["git", "rev-parse", "--show-toplevel"], capture_output=True, text=True
    )
    return None if proc.returncode != 0 else proc.stdout.strip()


def range_diff(at: str, path: str, root: str) -> str | None:
    """Run at the top level, because a repo-relative pathspec from a subdirectory matches nothing and git answers empty at exit 0, which would replay the stored line silently."""
    proc = subprocess.run(
        ["git", "diff", f"{at}..HEAD", "--unified=0", "--inter-hunk-context=0", "--", path],
        capture_output=True, text=True, cwd=root,
    )
    return None if proc.returncode != 0 else proc.stdout


def diff_lines(base: str, path: str, root: str, side: str = "RIGHT") -> set[int] | None:
    """The lines on one side that the pull request's diff shows at GitHub's own three lines of context, the only lines GitHub lets a thread anchor to."""
    proc = subprocess.run(
        ["git", "diff", f"{base}...HEAD", "--unified=3", "--inter-hunk-context=0", "--", path],
        capture_output=True, text=True, cwd=root,
    )
    if proc.returncode != 0:
        return None
    return hunk_lines(proc.stdout, side)


def hunk_lines(diff_text: str, side: str) -> set[int]:
    lines: set[int] = set()
    hunk = (r"^@@ -(\d+)(?:,(\d+))? \+\d+(?:,\d+)? @@" if side == "LEFT"
            else r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@")
    for match in re.finditer(hunk, diff_text, re.M):
        start = int(match.group(1))
        length = 1 if match.group(2) is None else int(match.group(2))
        lines.update(range(start, start + length))
    return lines


def header_path(raw: str, prefix: str) -> str | None:
    """The path a `---` or `+++` line, or one side of a `diff --git` line, names, decoded where git quoted it, or None where it lacks its prefix."""
    # git ends the line with a tab after a path holding a space.
    raw = unquote(raw.rstrip("\t"))
    return raw[len(prefix):] if raw.startswith(prefix) else None


def unquote(raw: str) -> str:
    """A path as git wrote it in a header, decoded where git quoted it for holding an unusual character."""
    if raw.startswith('"') and raw.endswith('"'):
        return codecs.escape_decode(raw[1:-1].encode("utf-8"))[0].decode("utf-8", errors="replace")
    return raw


def shown_files(diff_text: str) -> tuple[dict[str, str], list[str]]:
    """Each file's section of the pull request's diff, keyed by the path a finding names, and every header line whose path lacks its prefix."""
    sections: dict[str, str] = {}
    unprefixed: list[str] = []
    for section in re.split(r"^(?=diff --git )", diff_text, flags=re.M):
        new = re.search(r"^\+\+\+ (.*)$", section, re.M)
        old = re.search(r"^--- (.*)$", section, re.M)
        if new is None or old is None:
            continue
        # A deleted file's comments name its old path, since it has no new one.
        header, prefix = (old, "a/") if new.group(1) == "/dev/null" else (new, "b/")
        name = header_path(header.group(1), prefix)
        if name is None:
            unprefixed.append(header.group(0).rstrip("\t"))
        else:
            sections[name] = section
    return sections, unprefixed


def nul_paths(text: str) -> set[str]:
    """Read from `-z` output, because git's default output quotes a path holding an unusual character."""
    return {path for path in text.split("\0") if path}


def added_paths(base: str, root: str) -> set[str] | None:
    proc = subprocess.run(
        ["git", "diff", f"{base}...HEAD", "--name-only", "-z", "--diff-filter=A"],
        capture_output=True, text=True, cwd=root,
    )
    return None if proc.returncode != 0 else nul_paths(proc.stdout)


def no_base_side(where: str, path: str) -> str:
    return f"{where} is LEFT on {path}, which the pull request adds, so it has no base side to anchor to"


def threaded_ids(bodies: list[str]) -> set[int]:
    """Takes thread roots only, because a reply naming a held id at the start of a line would otherwise stand in for the thread that id never got."""
    found: set[int] = set()
    for body in bodies:
        first = rf_id(body)
        if first is None:
            continue
        if any(
            line.startswith(f"::RF{first}:: ") or line.startswith(f"RF{first} ")
            for line in body.splitlines()
        ):
            found.add(first)
    return found


def ledger_entries(bodies: list[str], key: str) -> list[dict]:
    entries: list[dict] = []
    for body in bodies:
        for block in re.findall(r"```json\n(.*?)\n```", body, re.DOTALL):
            try:
                data = json.loads(block)
            except json.JSONDecodeError:
                continue
            if isinstance(data, dict) and isinstance(data.get(key), list):
                entries.extend(e for e in data[key] if isinstance(e, dict))
    return entries


def held_entries(bodies: list[str]) -> list[dict]:
    return ledger_entries(bodies, HELD_KEY)


def followup_entries(bodies: list[str]) -> list[dict]:
    return ledger_entries(bodies, FOLLOWUP_KEY)


def followup(args: argparse.Namespace) -> int:
    """Each is kept as its own entry so the thread `release` opens carries the same reply-per-step shape a threaded finding collects."""
    disclaimer = Path(args.disclaimer_file).read_text(encoding="utf-8").strip()
    data = load_json(Path(args.entries), "follow-up entries")

    problems: list[str] = []
    if not disclaimer.startswith(DISCLAIMER_PREFIX):
        problems.append(
            f"the disclaimer does not open with {DISCLAIMER_PREFIX!r}, which is the whole "
            "of what every gate downstream tests"
        )
    if not isinstance(data, list) or not data:
        sys.exit("post-review: the follow-up entries file is not a non-empty JSON array")

    for position, entry in enumerate(data):
        where = f"entries[{position}]"
        if not isinstance(entry, dict):
            problems.append(f"{where} is not an object")
            continue
        rf = entry.get("rf")
        if not isinstance(rf, int) or isinstance(rf, bool) or rf < 1:
            problems.append(f"{where} rf is not a positive integer: {rf!r}")
        kind = entry.get("kind")
        if kind not in FOLLOWUP_KINDS:
            problems.append(f"{where} kind is not one of {'/'.join(FOLLOWUP_KINDS)}: {kind!r}")
        text = entry.get("text")
        if not isinstance(text, str) or not text.strip():
            problems.append(f"{where} text is empty or not a string")
        elif SUGGESTION_FENCE in text:
            problems.append(f"{where} text carries a {SUGGESTION_FENCE} fence")
        if kind == "verdict" and not isinstance(entry.get("closed"), bool):
            problems.append(f"{where} closed is not true or false: {entry.get('closed')!r}")
        elif (kind == "verdict" and isinstance(rf, int) and isinstance(text, str)
              and re.search(VERDICT_MARKER.format(rf=rf), text)):
            problems.append(f"{where} text carries its own verdict marker, which the script renders itself")

    if problems:
        print(f"post-review: {len(problems)} problem(s), nothing built", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 2

    ordered = sorted(data, key=lambda e: (e["rf"], FOLLOWUP_KINDS.index(e["kind"])))
    rows = [f"- ::RF{e['rf']}:: {e['kind']}" for e in ordered]
    body = "\n".join(
        [header(disclaimer, "held follow-up"), "",
         f"What the round did about {len({e['rf'] for e in ordered})} held finding(s), "
         "for `release` to copy into their threads once the push opens them:", ""]
        + rows
        + ["", "```json", json.dumps({FOLLOWUP_KEY: ordered}, ensure_ascii=False, indent=1), "```"]
    )
    Path(args.out).write_text(
        json.dumps({"event": "COMMENT", "body": body}, ensure_ascii=False, indent=1) + "\n",
        encoding="utf-8",
    )
    print(f"post-review: {len(ordered)} follow-up(s) -> {args.out}")
    for e in ordered:
        print(f"  ::RF{e['rf']}::  {e['kind']}")
    return 0


def header(disclaimer: str, via: str) -> str:
    return f"{disclaimer}\n>\n> via `pr-flow` review, {via}"


def verdict_text(rf: int, closed: bool, why: str) -> str:
    """The one rendering of a verdict's state, so neither route can word it differently."""
    return f"::RF{rf}::{'CLOSED' if closed else 'OPEN'}:: {why.strip()}"


def finding_note(entry: dict, disclaimer: str) -> str:
    via = {"plan": "released fix plan", "result": "released fix result",
           "verdict": "released re-review verdict"}[entry["kind"]]
    text = entry["text"].strip()
    # WHY: a ledger an older version posted has no flag and may carry its marker in the text, so it is copied rather than refused or marked twice.
    if entry["kind"] == "verdict" and isinstance(entry.get("closed"), bool):
        text = verdict_text(entry["rf"], entry["closed"], text)
    return f"{header(disclaimer, via)}\n\n{text}"


def finding_body(finding: dict, rf: int, disclaimer: str, via: str) -> str:
    emoji = SEVERITIES[finding["severity"]]
    return (
        f"{header(disclaimer, via)}\n\n"
        f"::RF{rf}:: {emoji} {finding['severity']} - {finding['finding'].strip()}\n\n"
        f"Failure scenario: {finding['failure_scenario'].strip()}"
    )


def record_body(
    data: dict,
    assigned: list[tuple[int, dict]],
    held: set[int],
    dropped: list[dict],
    plan_file: str,
    anchored_at: str,
    reviewed_at: str,
    disclaimer: str,
    via: str,
) -> str:
    lines = [header(disclaimer, via), ""]
    not_posted = f" {len(dropped)} more on the plan file, not posted." if dropped else ""

    if data["pass"] == "review":
        axes = ", ".join(data["axes_run"])
        lines.append(f"Review round on {len(assigned)} finding(s).{not_posted} Axes run: {axes}.")
        # A row rather than a sentence, so the head outlives the session that pinned it and reads as one of the record's entries.
        lines.append(f"- Reviewed at {reviewed_at}")
        # Its own row, so the line `passes` counts carries no other fact that could be edited out from under it.
        lines.append(f"- {PASS_MARKER} one full reviewer pass, counted against this "
                     f"pull request's cap")
    else:
        verdicts = data.get("verdicts", [])
        closed = sum(1 for v in verdicts if v.get("closed"))
        threaded = len(assigned) - len(held)
        lines.append(
            f"Scoped re-review: {closed} of {len(verdicts)} finding(s) verified closed, "
            f"{threaded} new finding(s) threaded, {len(held)} held for the push.{not_posted}"
        )

    if assigned:
        lines.append("")
        for rf, finding in assigned:
            emoji = SEVERITIES[finding["severity"]]
            tail = " - no thread yet, held for the push" if rf in held else ""
            lines.append(
                f"- ::RF{rf}:: {emoji} {finding['severity']} `{finding['axis']}` "
                f"{finding['path']}:{finding['line']}{tail}"
            )
    elif not dropped:
        lines.append("")
        lines.append("No findings.")

    if dropped:
        lines.append("")
        lines.append("## Not posted: on the plan file")
        lines.append("")
        lines.append(
            f"These are anchored in the branch's plan file, `{plan_file}`, and the flow bars "
            "editing a plan, so no thread opens and no id is issued. Each may still point at "
            "a problem elsewhere, such as the pull request body."
        )
        lines.append("")
        for finding in dropped:
            emoji = SEVERITIES[finding["severity"]]
            # WHY: one line per finding, so reviewer text cannot open a line with a legacy `RF7 ` id that highest-id would count.
            text = " ".join(finding["finding"].split())
            scenario = " ".join(finding["failure_scenario"].split())
            lines.append(
                f"- {emoji} {finding['severity']} `{finding['axis']}` "
                f"{finding['path']}:{finding['line']} - {text} Failure scenario: {scenario}"
            )

    # The ledger carries each held finding whole, because a thread cannot be opened later from a `file:line` with no finding text.
    if held:
        ledger = [
            {**{k: f[k] for k in FINDING_FIELDS}, "rf": rf, "at": anchored_at}
            for rf, f in assigned
            if rf in held
        ]
        lines.append("")
        lines.append("## Held for the push")
        lines.append("")
        lines.append(
            "These point at lines only the unpushed fix commits carry, so GitHub cannot "
            "anchor a thread to them yet. Their ids are reserved, and `:rp` posts each as "
            "a thread the moment its push lands."
        )
        lines.append("")
        lines.append("```json")
        lines.append(json.dumps({HELD_KEY: ledger}, ensure_ascii=False, indent=1))
        lines.append("```")

    return "\n".join(lines)


def build(args: argparse.Namespace) -> int:
    data = load_json(Path(args.findings), "findings file")
    disclaimer = Path(args.disclaimer_file).read_text(encoding="utf-8").strip()

    problems: list[str] = []

    if not disclaimer.startswith(DISCLAIMER_PREFIX):
        problems.append(
            f"the disclaimer does not open with {DISCLAIMER_PREFIX!r}, which is the whole "
            "of what every gate downstream tests"
        )

    if args.continue_from < 0:
        problems.append(f"--continue-from is negative: {args.continue_from}")

    if not isinstance(data, dict):
        sys.exit("post-review: the findings file is not an object")

    which_pass = data.get("pass")
    if which_pass not in PASSES:
        problems.append(f"pass is not one of {'/'.join(PASSES)}: {which_pass!r}")

    findings = data.get("findings")
    if not isinstance(findings, list):
        problems.append("findings is missing or not a list")
        findings = []

    # `--unpushed-diff` belongs to the rescope entrance alone, because a full pass runs on the pushed head.
    if which_pass == "review" and args.unpushed_diff is not None:
        problems.append(
            "--unpushed-diff was given on a review pass, which reads the pushed head and "
            "has nothing held to reason about"
        )
    elif which_pass == "re-review" and args.unpushed_diff is None:
        problems.append(
            "--unpushed-diff is missing on a re-review, so nothing can tell a finding "
            "GitHub can anchor from one only the unpushed fixes carry"
        )

    # Both directions are refused, because an argument silently ignored on one entrance is one nobody can reason about on either.
    reported = data.get("head")
    if which_pass == "re-review":
        for flag, value in (("--pinned-head", args.pinned_head), ("--head-now", args.head_now)):
            if value is not None:
                problems.append(
                    f"{flag} was given on a re-review, which reads the fix commits it was "
                    "handed rather than a head it was pinned to"
                )
        if reported is not None:
            problems.append(
                "head was given on a re-review, whose findings are counted against the "
                "local commits and whose reference is --anchored-at"
            )
    else:
        for flag, value in (("--pinned-head", args.pinned_head), ("--head-now", args.head_now)):
            if value is None:
                problems.append(
                    f"{flag} is missing on a review pass, so nothing says "
                    + ("what the reviewer was told to read" if flag == "--pinned-head"
                       else "whether the pull request has moved since")
                )
            elif not re.fullmatch(r"[0-9a-f]{7,40}", value):
                problems.append(f"{flag} is not a commit sha: {value!r}")
        if reported is None:
            problems.append(
                "head is missing on a review pass, so nothing confirms the reviewer read "
                "the version it was told to read"
            )
        elif not re.fullmatch(r"[0-9a-f]{7,40}", str(reported)):
            problems.append(f"head is not a commit sha: {reported!r}")
        else:
            # Two messages, because a merged one would leave a reader unable to tell an invalid pass from anchors that cannot resolve.
            if args.pinned_head is not None and reported != args.pinned_head:
                problems.append(
                    f"the reviewer read {reported} but was told to read "
                    f"{args.pinned_head}, so the pass judged something else"
                )
            if (
                args.pinned_head is not None
                and args.head_now is not None
                and args.pinned_head != args.head_now
            ):
                problems.append(
                    f"the pull request moved from {args.pinned_head} to {args.head_now} "
                    "during the round, so GitHub would resolve these anchors against "
                    "content the pass never read"
                )

    if which_pass == "review" and args.anchored_at is not None:
        problems.append(
            "--anchored-at was given on a review pass, whose findings become threads now "
            "and so never need their lines brought forward"
        )
    elif which_pass == "re-review":
        if args.anchored_at is None:
            problems.append(
                "--anchored-at is missing on a re-review, so a held finding's line could "
                "not be brought forward to the pushed head and would be replayed stale"
            )
        elif not re.fullmatch(r"[0-9a-f]{7,40}", args.anchored_at):
            problems.append(
                f"--anchored-at is not a commit sha: {args.anchored_at!r}"
            )

    if which_pass == "review" and args.verdicts_out is not None:
        problems.append(
            "--verdicts-out was given on a review pass, which carries no verdicts to render"
        )
    elif which_pass == "re-review" and args.verdicts_out is None:
        problems.append(
            "--verdicts-out is missing on a re-review, so its verdicts would reach their "
            "threads with no rendered state"
        )

    held_paths: set[str] = set()
    if which_pass == "re-review" and args.unpushed_diff is not None:
        try:
            diff_text = Path(args.unpushed_diff).read_text(encoding="utf-8")
        except FileNotFoundError:
            sys.exit(f"post-review: unpushed diff not found: {args.unpushed_diff}")
        held_paths = unpushed_paths(diff_text, problems)

    if which_pass == "review":
        axes_run = data.get("axes_run")
        if not isinstance(axes_run, list) or not axes_run:
            problems.append("axes_run is missing or empty, so nothing says which axes ran")
        elif [a for a in axes_run if a not in AXES]:
            problems.append(f"axes_run holds something that is not an axis: {axes_run!r}")
    elif which_pass == "re-review":
        verdicts = data.get("verdicts")
        if not isinstance(verdicts, list):
            problems.append("verdicts is missing or not a list")
        elif not verdicts and not findings:
            problems.append(
                "a re-review with neither verdicts nor findings has nothing to record"
            )
        else:
            for position, verdict in enumerate(verdicts):
                check_verdict(verdict, position, problems)

    try:
        added = nul_paths(Path(args.added_paths).read_text(encoding="utf-8"))
    except FileNotFoundError:
        sys.exit(f"post-review: added paths not found: {args.added_paths}")

    try:
        # WHY: a content line may carry any encoding, while the headers and paths read here are git's own UTF-8 or quoted ASCII.
        shown, unprefixed = shown_files(
            Path(args.pr_diff).read_text(encoding="utf-8", errors="replace")
        )
    except FileNotFoundError:
        sys.exit(f"post-review: pr diff not found: {args.pr_diff}")
    for line in unprefixed:
        problems.append(
            f"the pr diff's {line!r} carries no a/ or b/ prefix, so its path cannot be read; "
            "write it with --src-prefix=a/ --dst-prefix=b/"
        )
    if args.plan_file not in shown:
        problems.append(
            f"--plan-file {args.plan_file!r} is not a file the pull request's diff shows, so "
            "a finding on the real plan file would be posted as a thread"
        )

    for position, finding in enumerate(findings):
        check_finding(finding, position, problems)
        # WHY: a plan finding is never anchored, so an anchor GitHub would refuse cannot take the round down with it.
        if isinstance(finding, dict) and finding.get("path") == args.plan_file:
            continue
        # Refused here rather than left to GitHub, whose 422 fails the whole atomic post, and whose held copy would reserve an id release can never thread.
        if (isinstance(finding, dict) and finding.get("side") == "LEFT"
                and isinstance(finding.get("path"), str) and finding["path"] in added):
            problems.append(no_base_side(f"findings[{position}] side", finding["path"]))
        # WHY: a held finding is skipped because release tests its anchor after the push.
        if (isinstance(finding, dict) and isinstance(finding.get("path"), str)
                and isinstance(finding.get("line"), int) and finding.get("side") in SIDES
                and finding["path"] not in held_paths
                and finding["line"] not in hunk_lines(shown.get(finding["path"], ""), finding["side"])):
            problems.append(
                f"findings[{position}] (index {finding.get('index')}) "
                f"{finding['path']}:{finding['line']} {finding['side']} is not a line the pull "
                "request's diff shows, so GitHub would refuse the whole post on it"
            )
    check_indices(findings, problems)

    if problems:
        print(f"post-review: {len(problems)} problem(s), nothing built", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 2

    ordered = sorted(findings, key=lambda f: f["index"])
    # WHY: a plan finding's only remedy, editing the plan, is barred, so it takes no id that would owe a thread, a fix plan and a verdict.
    dropped = [f for f in ordered if f["path"] == args.plan_file]
    kept = [f for f in ordered if f["path"] != args.plan_file]
    assigned = [(args.continue_from + n, f) for n, f in enumerate(kept, start=1)]

    # Ids run over every finding whether or not it gets a thread, so a held id is reserved now and cannot be reissued.
    held = {rf for rf, f in assigned if f["path"] in held_paths}

    via_finding = "finding" if which_pass == "review" else "re-review finding"
    via_record = "round record" if which_pass == "review" else "re-review record"

    payload = {
        "event": "COMMENT",
        "body": record_body(
            data,
            assigned,
            held,
            dropped,
            args.plan_file,
            args.anchored_at or "",
            args.pinned_head or "",
            disclaimer,
            via_record,
        ),
        "comments": [
            {
                "path": f["path"],
                "line": f["line"],
                "side": f["side"],
                "body": finding_body(f, rf, disclaimer, via_finding),
            }
            for rf, f in assigned
            if rf not in held
        ],
    }

    for comment in payload["comments"]:
        if not comment["body"].startswith(DISCLAIMER_PREFIX):
            print("post-review: a built body does not open with the disclaimer", file=sys.stderr)
            return 2
        if SUGGESTION_FENCE in comment["body"]:
            print(f"post-review: a built body carries a {SUGGESTION_FENCE} fence", file=sys.stderr)
            return 2

    Path(args.out).write_text(
        json.dumps(payload, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )

    if which_pass == "re-review" and args.verdicts_out is not None:
        rendered = [
            {"rf": v["rf"], "closed": v["closed"],
             "body": f"{header(disclaimer, 're-review verdict')}\n\n"
                     f"{verdict_text(v['rf'], v['closed'], v['why'])}"}
            for v in data["verdicts"]
        ]
        Path(args.verdicts_out).write_text(
            json.dumps(rendered, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
        )
        print(f"post-review: {len(rendered)} verdict(s) -> {args.verdicts_out}")
        for v in rendered:
            print(f"  RF{v['rf']}  {'CLOSED' if v['closed'] else 'OPEN'}")

    print(
        f"post-review: {len(assigned)} finding(s) -> {args.out} "
        f"({len(assigned) - len(held)} threaded, {len(held)} held)"
    )
    for rf, finding in assigned:
        tail = "  HELD - no thread until the push" if rf in held else ""
        print(
            f"  index {finding['index']} -> RF{rf}  {finding['severity']:<6} "
            f"{finding['axis']:<9} {finding['path']}:{finding['line']}{tail}"
        )
    for finding in dropped:
        print(
            f"  index {finding['index']} -> no id  NOT POSTED - on the plan file "
            f"{finding['path']}:{finding['line']}"
        )
    if not assigned:
        print("  no findings posted; the record Review posts alone")
    return 0


def discard(args: argparse.Namespace) -> int:
    """A discarded pass posts nothing else, so without this record it is a spawn nobody is charged for."""
    disclaimer = Path(args.disclaimer_file).read_text(encoding="utf-8").strip()
    if not disclaimer.startswith(DISCLAIMER_PREFIX):
        print(
            f"post-review: the disclaimer file does not open with {DISCLAIMER_PREFIX!r}",
            file=sys.stderr,
        )
        return 2

    body = "\n".join([
        header(disclaimer, "discarded pass"),
        "",
        "A reviewer pass ran and its findings never reached this pull request, so this "
        "record is what charges it. It judged nothing that survives, and it is here "
        "to be counted.",
        "",
        f"- {PASS_MARKER} one full reviewer pass, counted against this pull request's cap",
        f"- Read at {args.head}",
        f"- Discarded because {args.why}",
    ]) + "\n"

    payload = {"event": "COMMENT", "body": body}
    Path(args.out).write_text(
        json.dumps(payload, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )
    print(f"post-review: discard record for {args.head} -> {args.out}")
    return 0


def passes(args: argparse.Namespace) -> int:
    bodies = review_bodies(Path(args.reviews))
    count = sum(1 for body in bodies if PASS_MARKER in body)
    # Said every time, because a pull request whose rounds ran before the marker existed is indistinguishable from one with no round.
    print(
        f"post-review: rounds posted before {PASS_MARKER} existed are not counted",
        file=sys.stderr,
    )
    print(count)
    return 0


def comment_listing(path: Path) -> list[dict]:
    """The listing is the flat array `gh api --paginate` writes without `--slurp`, since `--slurp` nests one array per page."""
    posted = load_json(path, "comments listing")
    wrong_shape = (
        "post-review: the comments listing is not one flat JSON array of comments - it must "
        "be the output of `gh api --paginate "
        "repos/{owner}/{repo}/pulls/<pr-number>/comments`, with no --slurp"
    )
    if not isinstance(posted, list):
        sys.exit(wrong_shape)
    # A non-object element is the `--slurp` shape, and filtering it out would answer 0 like a pull request with no round.
    if any(not isinstance(c, dict) for c in posted):
        sys.exit(wrong_shape)
    return posted


def comment_bodies(path: Path) -> list[str]:
    return [c["body"] for c in comment_listing(path) if isinstance(c.get("body"), str)]


def root_bodies(path: Path) -> list[str]:
    return [c["body"] for c in comment_listing(path)
            if isinstance(c.get("body"), str) and c.get("in_reply_to_id") is None]


def review_bodies(path: Path) -> list[str]:
    """A reserved id lives only in a review body until its push, so a reader that missed this surface would answer as though it had never been issued."""
    posted = load_json(path, "reviews listing")
    wrong_shape = (
        "post-review: the reviews listing is not one flat JSON array of reviews - it must "
        "be the output of `gh api --paginate "
        "repos/{owner}/{repo}/pulls/<pr-number>/reviews`, with no --slurp"
    )
    if not isinstance(posted, list):
        sys.exit(wrong_shape)
    if any(not isinstance(r, dict) for r in posted):
        sys.exit(wrong_shape)
    return [r["body"] for r in posted if isinstance(r.get("body"), str)]


def release(args: argparse.Namespace) -> int:
    """Exit 0 with no payload means nothing to release, the ordinary answer on a round that held nothing."""
    disclaimer = Path(args.disclaimer_file).read_text(encoding="utf-8").strip()
    bodies = review_bodies(Path(args.reviews))
    entries = held_entries(bodies)
    follow_ups = followup_entries(bodies)
    threaded = threaded_ids(root_bodies(Path(args.comments)))

    problems: list[str] = []
    if not disclaimer.startswith(DISCLAIMER_PREFIX):
        problems.append(
            f"the disclaimer does not open with {DISCLAIMER_PREFIX!r}, which is the whole "
            "of what every gate downstream tests"
        )

    for position, entry in enumerate(entries):
        for field in HELD_FIELDS:
            if field not in entry:
                problems.append(f"held[{position}] has no {field}")
    if problems:
        print(f"post-review: {len(problems)} problem(s), nothing built", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 2

    # Skipped rather than refused, because every earlier round's ledger stays in its Review for good.
    already = sorted({e["rf"] for e in entries} & threaded)
    pending = [e for e in entries if e["rf"] not in threaded]
    # Two ledgers naming one id means a round reissued it, and posting it twice would hide that.
    seen: set[int] = set()
    unique = []
    for entry in sorted(pending, key=lambda e: e["rf"]):
        if entry["rf"] in seen:
            print(
                f"post-review: RF{entry['rf']} is held twice, so an id was reissued",
                file=sys.stderr,
            )
            return 2
        seen.add(entry["rf"])
        unique.append(entry)

    if already:
        print("post-review: already threaded, skipped: " + ", ".join(f"RF{n}" for n in already))

    # Brought forward rather than replayed because the round kept committing after the hold, and checked here rather than on entry so a malformed ledger still exits `2` outside a repository.
    root = repo_root()
    if root is None:
        sys.exit(
            "post-review: release must run inside the branch's git repository - it brings "
            "each held finding's line forward with `git diff`, and cannot without one"
        )

    anchored: list[dict] = []
    notes: dict[int, str] = {}
    unthreadable: list[str] = []
    added = added_paths(args.base, root) or set()
    for entry in unique:
        if entry["side"] == "LEFT" and entry["path"] in added:
            unthreadable.append(
                no_base_side(f"RF{entry['rf']} - {entry['path']}:{entry['line']}", entry["path"])
            )
            continue
        if entry["side"] == "LEFT":
            # A LEFT anchor counts base lines, which no commit on the branch can move or rewrite.
            moved, rewritten = entry["line"], False
        else:
            diff = range_diff(entry["at"], entry["path"], root)
            if diff is None:
                unthreadable.append(
                    f"RF{entry['rf']} - git could not diff {entry['at']}..HEAD for {entry['path']}"
                )
                continue
            shifted = shift_line(diff, entry["line"])
            if shifted is None:
                unthreadable.append(
                    f"RF{entry['rf']} - the fixes deleted {entry['path']}:{entry['line']} "
                    "and wrote nothing in its place"
                )
                continue
            moved, rewritten = shifted
        # Every anchor is tested, not only a rewritten one: one anchor outside the diff refuses the whole atomic post, taking every other held finding's thread with it.
        shown = diff_lines(args.base, entry["path"], root, entry["side"])
        if shown is None:
            unthreadable.append(
                f"RF{entry['rf']} - git could not diff {args.base}...HEAD for {entry['path']}"
            )
            continue
        if moved not in shown:
            if rewritten:
                where = (f"the fixes rewrote {entry['path']}:{entry['line']}, and "
                         f"its replacement at :{moved}")
            elif moved != entry["line"]:
                where = f"the fixes moved {entry['path']}:{entry['line']} to :{moved}, which"
            else:
                where = f"{entry['path']}:{entry['line']}"
            unthreadable.append(
                f"RF{entry['rf']} - {where} is outside the diff against {args.base}"
            )
            continue
        if rewritten:
            notes[entry["rf"]] = (
                f"Held at `{entry['path']}:{entry['line']}` as of {entry['at']}. The fixes "
                "rewrote that line, so this thread sits on what replaced it."
            )
            print(
                f"post-review: RF{entry['rf']} rewritten {entry['path']}:{entry['line']}"
                f" -> :{moved}, its replacement"
            )
        elif moved != entry["line"]:
            print(
                f"post-review: RF{entry['rf']} moved {entry['path']}:{entry['line']}"
                f" -> :{moved}"
            )
        anchored.append({**entry, "line": moved})

    if not anchored and not unthreadable:
        print("post-review: nothing to release")
        return 0
    unique = anchored
    if not anchored:
        return report_unthreadable(unthreadable)

    rows = [
        f"- ::RF{e['rf']}:: {SEVERITIES[e['severity']]} {e['severity']} {e['path']}:{e['line']}"
        for e in unique
    ]
    payload = {
        "event": "COMMENT",
        "body": "\n".join(
            [header(disclaimer, "the release"), "",
             f"The push has landed, so {len(unique)} held finding(s) now have threads:", ""]
            + rows
        ),
        "comments": [
            {
                "path": e["path"],
                "line": e["line"],
                "side": e["side"],
                "body": finding_body(e, e["rf"], disclaimer, "released finding")
                + (f"\n\n{notes[e['rf']]}" if e["rf"] in notes else ""),
            }
            for e in unique
        ],
    }

    Path(args.out).write_text(
        json.dumps(payload, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )

    # Kept separate from the finding's own comment so a released thread collects the same reply-per-step shape a threaded one does.
    released = {e["rf"] for e in unique}
    plan = [
        {
            "rf": rf,
            "bodies": [
                finding_note(f, disclaimer)
                for f in sorted(
                    (f for f in follow_ups if f.get("rf") == rf),
                    key=lambda f: FOLLOWUP_KINDS.index(f["kind"])
                    if f.get("kind") in FOLLOWUP_KINDS else len(FOLLOWUP_KINDS),
                )
                if isinstance(f.get("text"), str) and f.get("kind") in FOLLOWUP_KINDS
            ],
        }
        for rf in sorted(released)
    ]
    plan = [entry for entry in plan if entry["bodies"]]
    Path(args.replies_out).write_text(
        json.dumps(plan, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )

    print(f"post-review: {len(unique)} held finding(s) -> {args.out}")
    for e in unique:
        print(f"  RF{e['rf']}  {e['severity']:<6} {e['path']}:{e['line']}")
    replies = sum(len(entry["bodies"]) for entry in plan)
    print(f"post-review: {replies} reply(ies) -> {args.replies_out}")
    missing = sorted(released - {entry["rf"] for entry in plan})
    if missing:
        print(
            "post-review: no follow-up recorded for "
            + ", ".join(f"RF{n}" for n in missing)
            + " - their threads open carrying the finding alone"
        )
    return report_unthreadable(unthreadable) if unthreadable else 0


def report_unthreadable(unthreadable: list[str]) -> int:
    """Exit `2` rather than a skip line, because a reserved id with no thread is one the merge gate refuses on."""
    print(
        f"post-review: {len(unthreadable)} held finding(s) cannot be threaded, and merge "
        "refuses until each has a thread:",
        file=sys.stderr,
    )
    for line in unthreadable:
        print(f"  {line}", file=sys.stderr)
    return 2


def unthreaded(args: argparse.Namespace) -> int:
    held = {e["rf"] for e in held_entries(review_bodies(Path(args.reviews)))
            if isinstance(e.get("rf"), int)}
    missing = sorted(held - threaded_ids(root_bodies(Path(args.comments))))
    if missing:
        print(
            "post-review: reserved with no thread: " + ", ".join(f"RF{n}" for n in missing),
            file=sys.stderr,
        )
        return 2
    print(f"post-review: every reserved id has a thread ({len(held)} held)")
    return 0


def highest_id(args: argparse.Namespace) -> int:
    bodies = comment_bodies(Path(args.comments)) + review_bodies(Path(args.reviews))
    ids = [rf for body in bodies for rf in rf_ids(body)]
    # Said rather than dropped, because ignoring a real issued id would reissue it.
    ignored = sorted({n for body in bodies for n in ignored_bare_ids(body)})
    uncounted = [n for n in ignored if n > max(ids, default=0)]
    if uncounted:
        print(
            "post-review: bare ids not counted, above the answer: "
            + ", ".join(f"RF{n}" for n in uncounted)
            + " - prose if this flow wrote them, an issued id if an older round did",
            file=sys.stderr,
        )
    print(max(ids, default=0))
    return 0


def verify(args: argparse.Namespace) -> int:
    payload = load_json(Path(args.payload), "payload")
    bodies = comment_bodies(Path(args.comments))

    if not isinstance(payload, dict) or not isinstance(payload.get("comments"), list):
        sys.exit("post-review: the payload has no comments array")

    problems: list[str] = []

    # Keyed on this round's own ids, because a path:line anchor or a count passes by accident on any round after the first.
    for comment in payload["comments"]:
        rf = rf_id(comment["body"])
        if rf is None:
            problems.append(f"a sent body carries no RF id: {comment['path']}:{comment['line']}")
            continue
        if not any(rf_id(body) == rf for body in bodies):
            problems.append(
                f"RF{rf} was sent for {comment['path']}:{comment['line']} and is not on the "
                "pull request; if this listing was read without --paginate it is a slice, "
                "not a result"
            )

    sent = len(payload["comments"])

    # A held finding is in no comments array, so its evidence is the ledger this payload carries.
    held = [e.get("rf") for e in held_entries([payload.get("body") or ""])]
    posted_reviews = review_bodies(Path(args.reviews))
    for rf in held:
        if not any(rf in rf_ids(body) for body in posted_reviews):
            problems.append(
                f"RF{rf} was held for the push and is not in any review body on the pull "
                "request, so its id is reserved nowhere and the next round will reissue it"
            )

    if problems:
        print(f"post-review: {len(problems)} problem(s)", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 2

    print(
        f"post-review: all {sent} finding(s) reconciled against the pull request"
        + (f", {len(held)} held id(s) found in the record" if held else "")
    )
    return 0


class Parser(argparse.ArgumentParser):
    """Exit 1 on a usage error, because `2` is the refusal code two gates read as a finding with no ids behind it."""

    def error(self, message: str) -> None:
        self.print_usage(sys.stderr)
        sys.exit(f"{self.prog}: error: {message}")


def main() -> int:
    parser = Parser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = parser.add_subparsers(dest="mode", required=True)

    b = sub.add_parser("build", help="findings file -> reviews-endpoint payload")
    b.add_argument("--findings", required=True, help="the reviewer's findings file")
    b.add_argument(
        "--disclaimer-file",
        required=True,
        help="file holding the AI disclaimer line; must open with '> 🤖'",
    )
    b.add_argument(
        "--continue-from",
        type=int,
        required=True,
        help="the highest RF id already on this pull request, or 0 for a first round",
    )
    b.add_argument(
        "--unpushed-diff",
        help="a `git diff` of the fix commits this round is holding; required on a "
             "re-review and refused on a review pass",
    )
    b.add_argument(
        "--anchored-at",
        help="the head the reviewer read, which a held finding's line is counted "
             "against; required on a re-review and refused on a review pass",
    )
    b.add_argument(
        "--pinned-head",
        help="the sha the reviewer was told to read; required on a review pass and "
             "refused on a re-review",
    )
    b.add_argument(
        "--head-now",
        help="the head the ref holds now, read immediately before this build; required "
             "on a review pass and refused on a re-review",
    )
    b.add_argument(
        "--added-paths",
        required=True,
        help="the paths the pull request adds, as `git diff --name-only -z "
             "--diff-filter=A` writes them; a LEFT finding on one is refused",
    )
    b.add_argument(
        "--pr-diff",
        required=True,
        help="the pull request's diff, as `git diff --unified=3 --inter-hunk-context=0 "
             "--src-prefix=a/ --dst-prefix=b/` writes it; an unheld finding on a line it "
             "does not show is refused",
    )
    b.add_argument(
        "--verdicts-out",
        help="where to write each verdict's rendered thread reply; required on a "
             "re-review and refused on a review pass",
    )
    b.add_argument(
        "--plan-file",
        required=True,
        help="the branch's plan file, as the pull request body's `## Plan overview` "
             "links it; a finding on it gets no thread and no id",
    )
    b.add_argument("--out", required=True, help="where to write the payload JSON")

    r = sub.add_parser("release", help="post-push: the held ledger back into threads")
    r.add_argument(
        "--reviews",
        required=True,
        help="the pull request's reviews, read with `gh api --paginate`",
    )
    r.add_argument(
        "--comments",
        required=True,
        help="the pull request's inline comments, read with `gh api --paginate`",
    )
    r.add_argument(
        "--disclaimer-file",
        required=True,
        help="file holding the AI disclaimer line; must open with '> 🤖'",
    )
    r.add_argument(
        "--base",
        required=True,
        help="the pull request's base as <remote>/<branch>; every held finding is anchored "
             "only where the diff against it shows the line, since GitHub refuses any other",
    )
    r.add_argument("--out", required=True, help="where to write the payload JSON")
    r.add_argument(
        "--replies-out",
        required=True,
        help="where to write the replies each released thread owes, for the workflow to "
             "post once the threads exist and have ids",
    )

    f = sub.add_parser("followup", help="record a held finding's plan, result and verdict")
    f.add_argument(
        "--entries",
        required=True,
        help="JSON array of {rf, kind, text}, kind being plan, result or verdict; a "
             "verdict entry also carries closed, true or false",
    )
    f.add_argument(
        "--disclaimer-file",
        required=True,
        help="file holding the AI disclaimer line; must open with '> 🤖'",
    )
    f.add_argument("--out", required=True, help="where to write the payload JSON")

    v = sub.add_parser("verify", help="reconcile a posted round against the pull request")
    v.add_argument("--payload", required=True, help="the payload that was sent")
    v.add_argument(
        "--comments",
        required=True,
        help="the pull request's inline comments, read with `gh api --paginate`",
    )
    v.add_argument(
        "--reviews",
        required=True,
        help="the pull request's reviews, read with `gh api --paginate`; a held id is "
             "reserved in a review body and nowhere else",
    )

    d = sub.add_parser("discard", help="the record a discarded reviewer pass leaves")
    d.add_argument(
        "--disclaimer-file",
        required=True,
        help="file holding the AI disclaimer line; must open with '> 🤖'",
    )
    d.add_argument("--head", required=True, help="the sha the discarded pass was told to read")
    d.add_argument(
        "--why",
        required=True,
        help="why the pass was discarded, completing 'Discarded because …'",
    )
    d.add_argument("--out", required=True, help="where to write the payload JSON")

    p = sub.add_parser("passes", help="how many full reviewer passes this pull request has had")
    p.add_argument(
        "--reviews",
        required=True,
        help="the pull request's reviews, read with `gh api --paginate`; every full pass "
             "and every discarded one leaves its marker here and nowhere else",
    )

    u = sub.add_parser("unthreaded", help="every held RF id that has no thread yet")
    u.add_argument(
        "--reviews",
        required=True,
        help="the pull request's reviews, read with `gh api --paginate`; a held id is "
             "reserved in a review body and nowhere else",
    )
    u.add_argument(
        "--comments",
        required=True,
        help="the pull request's inline comments, read with `gh api --paginate`",
    )

    h = sub.add_parser("highest-id", help="the highest RF id already on the pull request")
    h.add_argument(
        "--comments",
        required=True,
        help="the pull request's inline comments, read with `gh api --paginate`",
    )
    h.add_argument(
        "--reviews",
        required=True,
        help="the pull request's reviews, read with `gh api --paginate`; required because "
             "a held id lives in a review body until its push, and a read that skipped "
             "this surface would reissue it",
    )

    args = parser.parse_args()
    return {
        "build": build, "release": release, "followup": followup,
        "verify": verify, "highest-id": highest_id, "unthreaded": unthreaded,
        "discard": discard, "passes": passes,
    }[args.mode](args)


if __name__ == "__main__":
    sys.exit(main())
