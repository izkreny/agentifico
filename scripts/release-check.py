#!/usr/bin/env python3
"""Check a package tag's preconditions, before it is cut and again before it is pushed.

`AGENTS.md` owns the rules, under *How a package is released*. This decides the ones
`git` and `gh` can: the sweep issue is closed and carries the package's label, the tag
goes on the newest `origin/main` commit touching the package, its name is
`<name>_<version>` from the version at that commit and is not taken yet, it is
annotated, and its message opens with `<name> <version>` and the disclaimer beneath.

Usage:
    release-check.py <name> <sweep-issue>                          # before git tag
    release-check.py <name> <sweep-issue> --tag <name>_<version>   # before git push

It fetches `origin main` and reads everything at that commit, never the working tree,
which in a stack's worktree carries a version the trunk does not have yet.

This script is deliberately repository-specific, for the reason `version-check.py`
gives, and reads a package's version through that script rather than a copy of it.

Exit status: 0 clean, 1 refused, 2 usage, git or gh error.
"""

from __future__ import annotations

import argparse
import importlib.util
import json
import subprocess
import sys
from pathlib import Path

# WHY: loading the module would otherwise leave a bytecode cache in scripts/, an artifact no package owns.
sys.dont_write_bytecode = True
# WHY: the filename has a hyphen, so it loads by path rather than by import.
_spec = importlib.util.spec_from_file_location("version_check", Path(__file__).with_name("version-check.py"))
assert _spec is not None and _spec.loader is not None
vc = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(vc)

REMOTE = "origin"
TRUNK = f"{REMOTE}/main"
DISCLAIMER = "> 🤖"


class CheckError(Exception):
    pass


def package(name: str) -> tuple[str, str]:
    """The package's directory and manifest, as the trunk holds them."""
    found = []
    for directory, manifest in (("plugins", vc.PLUGIN_MANIFEST), ("skills", vc.SKILL_MANIFEST)):
        path = f"{directory}/{name}"
        if vc.git("ls-tree", "--name-only", TRUNK, "--", f"{path}/").strip():
            found.append((path, manifest.format(name=name)))
    if len(found) != 1:
        raise CheckError(f"no package named {name} on {TRUNK}" if not found else f"{name} is both a plugin and a skill")
    return found[0]


def sweep_refusals(name: str, issue: int) -> list[str]:
    proc = subprocess.run(
        ("gh", "issue", "view", str(issue), "--json", "state,stateReason,labels"), capture_output=True, text=True
    )
    if proc.returncode != 0:
        raise CheckError(f"gh issue view {issue} failed: {proc.stderr.strip()}")
    try:
        data = json.loads(proc.stdout)
    except json.JSONDecodeError:
        raise CheckError(f"gh issue view {issue} printed no JSON")
    found = []
    if data.get("state") != "CLOSED":
        found.append(f"sweep issue #{issue} is {str(data.get('state')).lower()}, and the tag waits for it to close")
    elif data.get("stateReason") != "COMPLETED":
        found.append(f"sweep issue #{issue} was closed as {str(data.get('stateReason')).lower()}, so no sweep ran")
    if name not in {label.get("name") for label in data.get("labels", [])}:
        found.append(f"sweep issue #{issue} does not carry the {name} label, so it swept another package")
    return found


def exists_locally(tag: str) -> bool:
    proc = subprocess.run(("git", "rev-parse", "-q", "--verify", f"refs/tags/{tag}"), capture_output=True)
    return proc.returncode == 0


def exists_on_remote(tag: str) -> bool:
    return bool(vc.git("ls-remote", "--tags", REMOTE, f"refs/tags/{tag}").strip())


def tag_refusals(given: str, wanted: str, sha: str, subject: str) -> list[str]:
    found = []
    if given != wanted:
        found.append(f"--tag {given} is not {wanted}, the name the trunk's version builds")
    if exists_on_remote(given):
        found.append(f"tag {given} already exists on {REMOTE}")
    if not exists_locally(given):
        found.append(f"tag {given} does not exist locally, so there is nothing to check yet")
        return found
    ref = f"refs/tags/{given}"
    target = vc.git("rev-parse", f"{ref}^{{commit}}").strip()
    if target != sha:
        found.append(f"tag {given} sits on {target}, not {sha}")
    if vc.git("cat-file", "-t", ref).strip() != "tag":
        found.append(f"tag {given} is lightweight, and a release tag is annotated")
        return found
    message = vc.git("cat-file", "tag", ref).partition("\n\n")[2].splitlines()
    first = message[0] if message else ""
    if first != subject:
        found.append(f'tag {given} opens with "{first}", not "{subject}"')
    beneath = next((line for line in message[1:] if line.strip()), "")
    if not beneath.startswith(DISCLAIMER):
        found.append(f"tag {given}: the line beneath the subject does not open with {DISCLAIMER}")
    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("name")
    parser.add_argument("sweep_issue", type=int)
    parser.add_argument("--tag")
    args = parser.parse_args()

    try:
        vc.git("fetch", "--quiet", REMOTE, "main")
        directory, manifest = package(args.name)
        sha, _, title = vc.git("log", "-1", "--format=%H %s", TRUNK, "--", directory).strip().partition(" ")
        text = vc.git_show(sha, manifest)
        version = vc.declared_version(manifest, text) if text is not None else None
        if not version:
            raise CheckError(f"{manifest} at {sha} declares no version to name the tag by")
        tag = f"{args.name}_{version}"
        print(f"release-check: {args.name} at {sha} {title}")
        print(f"release-check: tag {tag}")

        found = sweep_refusals(args.name, args.sweep_issue)
        if args.tag is None:
            if exists_locally(tag):
                found.append(f"tag {tag} already exists locally")
            if exists_on_remote(tag):
                found.append(f"tag {tag} already exists on {REMOTE}")
        else:
            found += tag_refusals(args.tag, tag, sha, f"{args.name} {version}")
    except (vc.GitError, CheckError) as error:
        print(f"release-check: {error}", file=sys.stderr)
        return 2

    print(f"release-check: {len(found)} refusal(s)" if found else "release-check: clean")
    for line in found:
        print(f"  {line}")
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main())
