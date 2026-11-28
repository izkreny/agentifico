#!/usr/bin/env python3
"""Check that every package a change touches also moves its own version.

A package is a directory under `plugins/` or `skills/`, released on its own
`<name>_<version>` tag. `AGENTS.md` owns the rule this enforces; the failure it
catches is a change to a package's files that leaves the package's version where
the last tag already claimed it.

Usage:
    version-check.py                 # origin/main...HEAD
    version-check.py <range>         # base..head, base...head, or one commit

Every path outside a `plugins/<name>/` or `skills/<name>/` directory is
repository-level: it belongs to no package and obliges no version to move.

This script is deliberately repository-specific: it encodes this repository's
package layout, which is why it lives here rather than inside the `gh-solo`
plugin, whose own scripts are generic because they ship to other trees.

It reads the paths a range touches, never an issue's package label: the label is
a claim about a change and the diff is the change.

It tests that a version increased. Which part increased follows from the commit
type - `feat` a minor, `fix` a patch - and that is prose for a reader, since one
branch can carry several types and the trunk's type does not exist until the
pull request has a title.

A three-dot range whose base is a remote-tracking ref is refused while the head
contains commits of the local branch of that name that the remote lacks, since those
commits would sit inside the range.

Exit status: 0 clean, 1 problems found, 2 usage or git error, or an unpushed base.
"""

from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys

DEFAULT_RANGE = "origin/main...HEAD"

PLUGIN_MANIFEST = "plugins/{name}/.claude-plugin/plugin.json"
SKILL_MANIFEST = "skills/{name}/SKILL.md"

ABSENT = (0, 0, 0)


class GitError(Exception):
    pass


def git(*args: str) -> str:
    proc = subprocess.run(("git",) + args, capture_output=True, text=True)
    if proc.returncode != 0:
        raise GitError(proc.stderr.strip() or f"git {' '.join(args)} failed")
    return proc.stdout


def git_show(rev: str, path: str) -> str | None:
    """File content at a revision, or None where the revision has no such file."""
    proc = subprocess.run(("git", "show", f"{rev}:{path}"), capture_output=True, text=True)
    return proc.stdout if proc.returncode == 0 else None


def refuse_unpushed(base: str, head: str) -> None:
    """Refuse a remote-tracking base when head contains local parent commits it lacks.

    The range counts from the merge base with the remote ref, so a parent's bump that
    was never pushed sits inside the range and satisfies the branch stacked on it. A
    local parent commit head does not contain never enters the range, so it is no reason
    to refuse; nor can a parent this clone holds no branch for be checked at all.
    """
    remote, _, branch = base.partition("/")
    if not branch:
        return
    if subprocess.run(("git", "show-ref", "--verify", "--quiet", f"refs/remotes/{base}")).returncode:
        return
    if subprocess.run(("git", "show-ref", "--verify", "--quiet", f"refs/heads/{branch}")).returncode:
        return
    fork = git("merge-base", branch, head).strip()
    if subprocess.run(("git", "merge-base", "--is-ancestor", fork, base)).returncode:
        raise GitError(
            f"{head} contains commits of {branch} that {remote} lacks; "
            f"push {branch} before checking against it"
        )


def split_range(spec: str) -> tuple[str, str]:
    if "..." in spec:
        base, head = spec.split("...", 1)
        head = head or "HEAD"
        refuse_unpushed(base, head)
        return git("merge-base", base or "HEAD", head).strip(), head
    if ".." in spec:
        base, head = spec.split("..", 1)
        return base, head or "HEAD"
    return f"{spec}^", spec


def package_of(path: str) -> tuple[str, str] | None:
    """The package owning a path, as (manifest, label), or None for repo-level."""
    parts = path.split("/")
    if len(parts) < 3:
        return None
    if parts[0] == "plugins":
        return PLUGIN_MANIFEST.format(name=parts[1]), f"plugins/{parts[1]}"
    if parts[0] == "skills":
        return SKILL_MANIFEST.format(name=parts[1]), f"skills/{parts[1]}"
    return None


def skill_version(text: str) -> str | None:
    """`metadata.version` from a SKILL.md's frontmatter."""
    if not text.startswith("---"):
        return None
    end = text.find("\n---", 3)
    frontmatter = text[:end] if end != -1 else text
    in_metadata = False
    for line in frontmatter.splitlines():
        if re.match(r"^metadata:\s*$", line):
            in_metadata = True
            continue
        if in_metadata:
            if re.match(r"^\S", line):
                in_metadata = False
                continue
            found = re.match(r"^\s+version:\s*[\"']?([^\"'\s]+)", line)
            if found:
                return found.group(1)
    return None


def declared_version(manifest: str, text: str) -> str | None:
    if manifest.endswith(".json"):
        try:
            return json.loads(text).get("version")
        except json.JSONDecodeError:
            return None
    return skill_version(text)


def parse(version: str) -> tuple[int, ...] | None:
    if not re.fullmatch(r"\d+(\.\d+)*", version):
        return None
    return tuple(int(part) for part in version.split("."))


def aligned(left: tuple[int, ...], right: tuple[int, ...]) -> tuple[tuple[int, ...], ...]:
    """Both versions zero-padded to one length, so 1.1 does not sort below 1.1.0."""
    width = max(len(left), len(right))
    return left + (0,) * (width - len(left)), right + (0,) * (width - len(right))


def problems(base: str, head: str) -> tuple[list[str], int]:
    changed = git("diff", "--name-only", base, head).splitlines()
    packages: dict[str, str] = {}
    for path in changed:
        owner = package_of(path)
        if owner:
            packages[owner[1]] = owner[0]

    found = []
    for label in sorted(packages):
        manifest = packages[label]
        at_head = git_show(head, manifest)
        if at_head is None:
            # A retirement is the whole package gone, not its manifest gone: files left
            # behind mean a package that still ships with no version to compare.
            if git("ls-tree", "-r", "--name-only", head, "--", f"{label}/").strip():
                found.append(f"{label}: changed, and carries no {manifest}")
            continue
        declared = declared_version(manifest, at_head)
        if declared is None:
            field = "metadata.version" if manifest.endswith("SKILL.md") else "version"
            found.append(f"{label}: changed, and {manifest} declares no {field}")
            continue
        new = parse(declared)
        if new is None:
            found.append(f"{label}: {manifest} declares an unreadable version, {declared!r}")
            continue
        was = git_show(base, manifest)
        old = ABSENT
        if was is not None:
            previous = declared_version(manifest, was)
            old = parse(previous) if previous else ABSENT
            if old is None:
                old = ABSENT
        new_parts, old_parts = aligned(new, old)
        if new_parts < old_parts:
            found.append(
                f"{label}: changed, and its version went back from "
                f"{'.'.join(str(part) for part in old)} to {declared} "
                f"({manifest} moves forward when the package changes)"
            )
        elif new_parts == old_parts:
            found.append(
                f"{label}: changed, and its version stayed at {declared} "
                f"({manifest} moves when the package does)"
            )
    return found, len(packages)


def main() -> int:
    parser = argparse.ArgumentParser(add_help=True, description=__doc__)
    parser.add_argument("range", nargs="?", default=DEFAULT_RANGE)
    args = parser.parse_args()

    try:
        base, head = split_range(args.range)
        found, seen = problems(base, head)
    except GitError as error:
        print(f"version-check: {error}", file=sys.stderr)
        return 2

    print(f"version-check: {seen} package(s) touched, {len(found) or 'no'} problem(s)")
    for line in found:
        print(f"  {line}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
