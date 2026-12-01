# gh-solo, in this repository

Per-repository facts the `gh-solo` plugin reads. Only what differs from its defaults, or what it refuses to guess, is written down here.

`AGENTS.md` holds what is true of this repository and not of this loop: what it is, its layout, and the package scheme. It is deliberately minimal, so a convention it does not state is owned by the plugin or by the agent's own instructions rather than missing.

## Settings

Every key the plugin reads is in this block, per `plugins/gh-solo/skills/pr-flow/references/repo-config.md`, which owns the schema. *Labels* and *The commit header format* say why `mandatory_axis` and `commit_scope` hold what they do.

```json
{
  "reviewer_model": "opus",
  "mandatory_axis": {
    "name": "package",
    "labels": {
      "gh-solo": "plugins/gh-solo/",
      "typescript-native-lsp": "plugins/typescript-native-lsp/",
      "rails-style": "skills/rails-style/",
      "text-guru": "skills/text-guru/",
      "agents-guru": "skills/agents-guru/",
      "socratic-tutor": "skills/socratic-tutor/",
      "action-policy-guru": "skills/action-policy-guru/",
      "glossary-guru": "skills/glossary-guru/",
      "ruby-sensei": "skills/ruby-sensei/",
      "repo": "the repository itself: README.md, .claude-plugin/marketplace.json, LICENSE, AGENTS.md, this file"
    }
  },
  "commit_scope": "label"
}
```

## Check commands

There is no CI and no build. Every gate is one of the commands under *Check commands*, and each runs locally.

**The plugin's own files, this file, `.agents/dependencies.md`, `AGENTS.md` and the open branch's own plan**, from the repository root:

```bash
python3 plugins/gh-solo/skills/pr-flow/scripts/docs-check.py plugins/gh-solo .agents/gh-solo.md .agents/dependencies.md AGENTS.md \
  $(git diff --name-only origin/main...HEAD -- docs/plans) --plans docs/plans
```

**A merged plan is not read, and the open branch's own plan is.** A plan is a record of intent and stays as written, so the paths a merged one names go stale by design: reading them back asks for a permanent ignore span per rewrite the repository has ever done. The substitution names every plan still being written, which on the upper branch of a stack is one per branch in it, per *On a stacked branch the range is the pull request's base, because the trunk range spans the whole stack*. It is unquoted on purpose: the script falls back to the whole tree when it is handed no target, and `Path("")` is the current directory, so a quoted substitution on a branch that carries no plan yet would hand it an empty string and scan the repository root. Unquoted, an empty result contributes no word at all and the named targets stand alone; plan filenames carry no spaces, so nothing else splits.

### Running the docs check

**A path relative to a package opens with a placeholder**, as `<skill-dir>/SKILL.md`, from the set *Paths must survive any working directory and any machine* in `skills/agents-guru/workflows/new.md` names. The script skips any span holding `<` or `>`, so a placeholder needs no ignore.

**The command takes no `--ignore`.** `--ignore` skips a matching *span* rather than a file, so `--ignore 'AGENTS.md'`, `--ignore 'CLAUDE.md'` and `--ignore '.agents/*'` would skip exactly the cross-links between this file and `AGENTS.md` - the spans most worth checking, since `AGENTS.md` and this file exist here where in a served repository they do not. Never add one to make an output quieter.

**`skills/` is deliberately not a target.** Those skills carry home-relative paths this script cannot resolve, and they are checked by their own tooling, so widening the target to the repository root reports failures that are not failures.

**Read the exit code, not the output.** A run piped through `tail` reports the pipe's status, so a chained command runs anyway; this has caused a broken path to be committed here twice. Use `set -o pipefail`, or read `${PIPESTATUS[0]}`, or do not pipe it.

### The plan check

**The open branch's own plan, by its structure**, from the repository root:

```bash
python3 plugins/gh-solo/skills/pr-flow/scripts/plan-check.py $(git diff --name-only origin/main...HEAD -- docs/plans)
```

The substitution is the docs check's, unquoted for the same reason. A branch carrying no plan hands the script no file, and it exits 2 rather than passing, since every branch here has one. It needs the same Vale as the agents-guru check.

### The version check

**Every package a branch touches has moved its own version**, per *Each plugin, and each skill under `skills/`, is a package* in `AGENTS.md`, which owns the rule. Fetch first, then compare the branch with its pull request's base:

```bash
git fetch origin
python3 scripts/version-check.py "origin/$(gh pr view --json baseRefName -q .baseRefName)...HEAD"
```

It takes a range or a single commit, and compares `origin/main...HEAD` when given none. It reads the paths a change touches rather than the issue's package label, so relabelling an issue cannot satisfy it; which part of the version moved is left to a reader, since one branch can carry several commit types.

**On a stacked branch the range is the pull request's base, because the trunk range spans the whole stack.** `origin/main...HEAD` resolves through `git merge-base`, which on an upper branch of a stack predates every branch below it. A lower branch's bump would then satisfy an upper branch that moved no version. The base is the branch below in a stack and `main` otherwise, so one command serves both.

**The range reads the parent as pushed, so the parent's bump must be on the remote before this gate runs.** A bump still local to the parent sits inside the range and satisfies the branch stacked on it. The fetch is what makes a pushed bump visible. The ref stays `origin/<base>`, because a local `main` can lag the trunk. With no pull request the substitution is empty, and the script exits 2 rather than passing.

**A sweep branch runs the bare `python3 scripts/version-check.py` instead.** Its version is measured from the trunk, per *What the sweep does*, so in a patch release it sits below the branch under it and the base range would refuse it. The trunk range checks what the tag depends on: that the stack as a whole moved the package's version before `gh stack merge` publishes it.

Every branch's plan lists it in `## Verification`, which is what makes it a gate rather than a command nobody runs: `ready` and `merge` both refuse on an unticked box. A branch touching no package passes it without exercising anything, and that is the correct answer for such a branch rather than a reason to leave it out.

### The agents-guru check

**The agents-guru check, on every package it runs clean on**, after any edit under that package's own directory. An edit under `skills/agents-guru/` owes the run on every listed package, since that package's rules judge them all. The packages are:

- `plugins/gh-solo`
- `plugins/typescript-native-lsp`
- `skills/text-guru`
- `skills/agents-guru`
- `skills/socratic-tutor`
- `skills/action-policy-guru`
- `skills/ruby-sensei`
- `skills/glossary-guru`

`<package-dir>` is each of them the branch owes the run on:

```bash
node skills/agents-guru/scripts/check.js <package-dir>
```

The repository's own files owe the same check, on any branch that edits `AGENTS.md`, `.agents/gh-solo.md` or `.agents/dependencies.md`, and on any edit under `skills/agents-guru/`, whose rules judge these files too. *Skill files follow the agents-guru rules* in `AGENTS.md` holds them to the standard, and this run enforces it:

```bash
node skills/agents-guru/scripts/check.js AGENTS.md .agents/gh-solo.md .agents/dependencies.md
```

The check needs the `npm ci` and the Vale that *The agents-guru package's checks* name. **A package joins this list the day the check exits zero on it.** A package still carrying findings stays off, so no branch has to clear another package's backlog to pass its own gate. Its sweep, or an issue of its own, is what puts it here.

**Here a run over a package root is a gate, not a survey.** `skills/agents-guru/workflows/check.md` calls a run over a directory of skills a survey, because it may reach a skill someone else maintains. Every skill under a package here is this repository's own, so a non-zero exit is this repository's work.

**Unlike `/agents-guru review`, this check is a `## Verification` entry.** It is a set of rules with an exit code, where the review is a whole-skill judgement, per *The skill review is its own issue, not a branch's gate*.

**The agents-guru package's checks**, after any edit under `skills/agents-guru/`: its suite and its lint, beside the agents-guru check it owes as a listed package. Each needs a one-time `npm --prefix skills/agents-guru ci`, and the suite and the check each need the Vale that `skills/agents-guru/scripts/check.js` requires, on `PATH`, since the check runs the package's prose rules through it and the suite runs those same rules against their fixtures:

```bash
npm --prefix skills/agents-guru test
npm --prefix skills/agents-guru run lint
```

**A package that declares a `lint` script in its own manifest owes that run beside its suite.** The rule is the manifest rather than the command, so a package that later ships a linter is already covered and owes this file no edit. What `skills/agents-guru/package.json` declares runs Biome, which neither its suite nor its own check invokes, so a branch that skips it leaves that package's JavaScript unlinted and nothing else catches it.

A lint finding is fixed in the code, never suppressed, unless the owner approves that one suppression. This covers a `biome-ignore` comment and any other linter's suppression directive. Before writing one, ask the owner on the branch, naming the line and why no fix works, and record the approval in the pull request's `## Settled`. A suppression carries only a stated reason, and no gate checks that the reason is true. The `lint` script in `skills/agents-guru/package.json` fails on any `biome-ignore` in that package's JavaScript, so an approved one also needs its file excluded from that search, and the owner's approval covers that edit.

**The agents-guru package's mutation run is a step of that package's sweep, never a branch's `## Verification` entry.** It sets no break threshold, so no score fails it and its exit code proves only that it finished. What it yields is the score and the surviving mutants, each of which the sweep triages. It needs the same `npm ci` and Vale as the suite. Its incremental file is ignored rather than committed, so a run reruns every mutant on a tree that holds none:

```bash
npm --prefix skills/agents-guru run mutate
```

#### Packages off the list

A listed package that fails on a finding no branch caused comes off the list on the branch that finds it, and the issue tracking that finding puts it back once the check exits zero on it again.

### The benches

**The version check's bench**, after any edit to `scripts/version-check.py`:

```bash
bash scripts/test-version-check.sh
```

**The release check's bench**, after any edit to `scripts/release-check.py` or `scripts/version-check.py`, whose version reading it loads:

```bash
bash scripts/test-release-check.sh
```

**The action-policy-guru upstream check's bench**, after any edit to `skills/action-policy-guru/scripts/check-upstream.sh`:

```bash
bash skills/action-policy-guru/scripts/test-check-upstream.sh
```

**The glossary-guru rule script's bench**, after any edit to `skills/glossary-guru/scripts/glossary-rule.py` or `skills/glossary-guru/assets/vale.ini.template`, needing Vale on `PATH`:

```bash
bash skills/glossary-guru/scripts/test-glossary-rule.sh
```

**The typescript-native-lsp manifest test**, after any edit under `plugins/typescript-native-lsp/`, needing the `tsc` of TypeScript 7.0 or later on `PATH`:

```bash
python3 plugins/typescript-native-lsp/tests/test-manifest.py
```

#### The plugin's benches

**The docs check's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/docs-check.py`:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-docs-check.sh
```

**The plan check's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/plan-check.py`, `plugins/gh-solo/.vale.ini` or a rule under `plugins/gh-solo/assets/`:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-plan-check.sh
```

**The posting script's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/post-review.py`:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-post-review.sh
```

**The watch script's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/watch.py`:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-watch.sh
```

**The config reader's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/read-config.py`:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-read-config.sh
```

#### The setup and settings benches

**The setup script's bench**, after any edit to `plugins/gh-solo/skills/setup/scripts/setup.py`, its template `plugins/gh-solo/skills/setup/assets/gh-solo.md` or `plugins/gh-solo/skills/pr-flow/scripts/read-config.py`, whose lookup it imports:

```bash
bash plugins/gh-solo/skills/setup/scripts/test-setup.sh
```

**The settings gate's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/settings-check.py` or `plugins/gh-solo/skills/setup/scripts/setup.py`, whose expected values and protection test it loads:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-settings-check.sh
```

#### The criteria, keys and trunk-push benches

**The criteria check's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/criteria-check.py` or `plugins/gh-solo/skills/pr-flow/scripts/read-config.py`:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-criteria-check.sh
```

**The keys check's bench**, after any edit to `plugins/gh-solo/skills/pr-flow/scripts/keys-check.py`, `plugins/gh-solo/skills/pr-flow/scripts/plan-check.py` or a key rule under `plugins/gh-solo/assets/GhSolo/`:

```bash
bash plugins/gh-solo/skills/pr-flow/scripts/test-keys-check.sh
```

**The trunk-push hook's bench**, after any edit to `plugins/gh-solo/hooks/ask-before-trunk-push.py`:

```bash
bash plugins/gh-solo/hooks/test-ask-before-trunk-push.sh
```

### The manifests and the READMEs

**What a plugin's two manifests share, and which fields must be kept in step.** A plugin's entry in `.claude-plugin/marketplace.json` and its own `plugins/<name>/.claude-plugin/plugin.json` overlap by schema rather than by convention: an entry may carry any field of the plugin manifest, plus the entry-only `source`, `category`, `tags`, `strict`, `relevance`, `headers` and `headersHelper`. So the answer is finite and worth writing out rather than remembering.

| Field | Lives in | Kept in step |
| --- | --- | --- |
| `name` | both | Yes, exactly. It is the plugin's id, and two names disagreeing is a marketplace entry pointing at nothing. |
| `description` | both | Yes. This is the pair that has drifted before, which is why the agreement is checked rather than remembered. |
| `keywords` in the manifest, `tags` in the entry | one each | Yes, the same values. They are different fields with different names, and nothing here wants a plugin advertised differently in its entry and its manifest; they have already drifted by one value. |
| `version` | the manifest only | No, and never. The entry's copy is read only when the manifest has none, so a version there could drift and could never be read - `AGENTS.md` owns why, under *How a package is released*. |
| `homepage` | the manifest only | No, for the reason `author`, `repository` and `license` are not: the marketplace's own `owner` block already says who publishes this, so an entry's copy would buy a drift surface and nothing else. |
| `author`, `repository`, `license` | the manifest only | No. The marketplace's own `owner` block already says who publishes this, so copying them into an entry buys a drift surface and nothing else. |
| `category`, `source` | the entry only | No; the plugin manifest has no such fields. |
| `strict`, `relevance`, `headers`, `headersHelper` | the entry only | No; the plugin manifest has no such fields, and no entry here sets them. An entry that gains one owes this table a row of its own rather than falling under this one. |

**The agreement is checked rather than remembered**, because copies kept in step by prose alone drift apart unseen, as `description` and `keywords` did:

```bash
python3 scripts/manifest-check.py
```

It reads every plugin the marketplace lists, so a second plugin landing beside the first needs no edit here and none in the script. What it decides is the table's `name`, `description` and `keywords`/`tags` rows plus the absence of `version` from the entry - the rows whose answer a script can decide, the rest being judgement. A branch touching any manifest owes this run; a branch touching none does not.

**The manifest check's bench**, after any edit to `scripts/manifest-check.py`:

```bash
bash scripts/test-manifest-check.sh
```

**Mermaid diagrams in any README** are verified by rendering them, never by reading them. `mmdc` needs a puppeteer config naming a browser executable; one key is enough, and the renderer exits non-zero with a parse error on a broken diagram, which is what makes a clean run mean something.

## Labels

**The package axis replaces the plugin's Layer axis.** The plugin's own standards call the `backend`/`frontend`/`fullstack`/`infra`/`docs` set a default rather than a law, and this repository has no such split: it has packages, each released on its own tag. The axis rules carry over - exactly one value, mandatory, an epic exempt - and the labels with what each one's deliverable is are the `mandatory_axis` key in *Settings*.

**The label is where the deliverable lands, not every directory the branch touches.** A change to the plugin that also updates its README is `gh-solo`; ask what the issue would be closed *for*.

**A new package arrives with a new value.** The axis is the set of packages, so it grows when `plugins/` or `skills/` does, and the `mandatory_axis` key is what a new directory owes an edit to. The plugin's mandatory-axis audit builds its exclusions from that key, so the new value needs no edit anywhere else.

## The skill review is its own issue, not a branch's gate

**`/agents-guru review <path>` reviews a whole skill, so it is never a `## Verification` entry.** A skill change carries no such box. Run once against `plugins/gh-solo/skills/pr-flow`, it returned nine findings and not one was in the diff of the branch that triggered it; a per-branch gate built on a whole-file review reports something unrelated every time, and such a gate gets waved through.

**The sweep is its own issue, one per package, and it must have run before that package's `<name>_<version>` tag is cut**, carrying that package's own label. Open is not run: an issue nobody has worked is a review nobody has done, and a tag over one asserts something untrue, which is the whole thing a tag is for here. A release is when the whole file matters, and a trigger tied to one fires where a habit does not.

**Where a package's work is an epic, that sweep issue is the epic's last child**, per *How a package is released* in `AGENTS.md`, which owns the rule and the reason.

**The sweep's invocation, with the context a run needs**, so starting one is a paste rather than a recall. `<package-dir>` is `plugins/<name>` or `skills/<name>`, per *How a package is released* in `AGENTS.md`:

```text
/agents-guru review <package-dir>

This is the sweep that precedes the <name>_<version> tag.
```

**The sweep issue's title names the moment the sweep must run by.** An epic's last child is `sweep <name> before epic #<epic-number> merges`. A sweep outside an epic is `sweep <name> before its next tag`, or `sweep <name> before its first tag` for a package that has never been tagged. A title naming a moment after the one the sweep must run by tells the next reader the sweep can wait.

### What the sweep does

**Where the package's work is a stack, the sweep sets the release's version on its own branch**, measured from the version on the trunk. It is a major when any commit or pull request title in the stack carries `!` or a `BREAKING CHANGE:` trailer, otherwise a minor when any is a `feat`, otherwise a patch. The other branches of the stack each took a patch, and the sweep's version is measured from the trunk rather than from them, so a trunk at 5.2.1 under a stack holding one breaking branch lands 6.0.0. *A stacked branch moves only the patch because no installer can fetch the versions in between* in `AGENTS.md` owns why.

**The sweep's record lives on its issue, in two comments.** The findings comment has one row per `AGF{n}`: its severity, where it is, the defect, what it costs and the fix the reviewer proposed. The verdicts comment has one row per id once Step 5 of `skills/agents-guru/workflows/review.md` has run, with the commit that answered it. Rows are kept in the reviewer's own words, with every path rewritten relative to the repository root, because the repository is public and a path relative to a package or to one machine resolves nowhere for a later reader.

The sweep's last act is re-mining the Vale phrase lists, per *How a phrase list grows* in `skills/agents-guru/references/maintaining.md`, which owns when it runs and what it reads. Every package's sweep runs it, because a finding on any package's prose is a phrase the lists want.

New tokens land on the sweep's own branch only when the package is `agents-guru`. The lists live under `skills/agents-guru/assets/`, so any other sweep that landed them would move a second package's version inside its own release, per *Each plugin, and each skill under `skills/`, is a package* in `AGENTS.md`. That sweep opens an `agents-guru` issue for its tokens instead.

The sweep issue carries the step as its last acceptance criterion, naming the sources *How a phrase list grows* lists. It records on itself which findings and commits were read. The criterion is what `merge` audits, so a skipped step is reported at the door rather than lost. The record lets a later sweep over the same range skip what this one already judged.

**Every finding the reading stands behind is fixed on the sweep's own branch, and nothing waits for a later release.** This is the rule for every sweep, an epic's last child included, so no epic states an answer of its own to it. The tag asserts the package was read whole, so a defect found and left standing makes that assertion false. Whether a finding is a defect at all is settled by `skills/agents-guru/workflows/review.md` Step 5, which has the resumed reviewer confirm or refute one set aside as phantom. A hotfix is the one release that triages, per *A hotfix runs the sweep too* in `AGENTS.md`.

**That holds when the fix lands outside the package, in `AGENTS.md` or this file.** Both are held to the agents-guru rules, per *Skill files follow the agents-guru rules* in `AGENTS.md`, and a repository-level path moves no version, so the sweep's branch carries the edit without asking. A restatement left behind would reach the trunk disagreeing with the rule it copies.

**The run is inline, and the reviewer that produced the findings is kept resumable with its id**, which is what `skills/agents-guru/workflows/review.md` Step 5 asks for when it later judges the fix commit.

**The change itself is covered by the round**, against the standard `AGENTS.md` states under *Skill files follow the agents-guru rules*. The reviewer reads that file by its own precedence, so a broken mechanical rule is an ordinary `standards` finding.

## What an epic here must carry

**This section is addressed to whoever writes an epic, where *How a package is released* in `AGENTS.md` addresses whoever cuts the release.** Those are the same rules read from two ends, and an epic author reading the release end has to re-derive what their own issue owes. What is here is what the epic body has to say and what a child's criteria may not; each rule stated elsewhere is pointed at rather than copied.

**What the epic author owes is the shape *An epic's work is stacked, and the stack is the release train* and *A package epic's last child is that package's sweep issue, and its branch is the stack's top branch* in `AGENTS.md` assume.** Those sections own the rules and their reasons. The epic's part is the sweep opened as a child of the epic rather than beside it, and written last so that its branch is the one every other child sits under.

**A child that joins an epic already carrying a sweep goes below the sweep, never after it.** The sweep's branch is the stack's top because it contains every branch below it, so a child stacked above the sweep ships in the same tag as a package the sweep never read. It follows from the last-child rule rather than adding to it, and it is stated here because a child arriving mid-epic is when the question is asked.

**The sweep's finding rule is not the epic's to answer.** It is stated once, for every sweep, under *The skill review is its own issue, not a branch's gate*, which owns it and names the hotfix exception `AGENTS.md` carries. An epic that writes its own version of it acquires a second copy that can disagree with the first.

### A child's dependencies and criteria

**What `blockedBy` records on an epic child is usually serialisation on shared files rather than a logical dependency.** The child below often has to land first only because both edit the same paths, which is a different fact from needing its work, and the child's `## Dependencies` says whether it is serialisation or a need, so a reader is not left inferring a need that is not there. That the relation records the stack's order, and is never cleared to get past a gate, is *An epic child's blocker is its stack parent, not a wait*.

**The tag belongs to the epic's own `## Done when`, so no child carries it as an acceptance criterion.** It is cut by hand rather than by any branch's merge, per *The tag is cut by hand, once that package's sweep issue is closed, and never as part of a branch's merge* in `AGENTS.md`, so a child holding that box holds one its own branch cannot close.

**No child's criteria turn on another child being merged.** `gh stack merge` lands the stack at once and no child merges before the top branch, so such a criterion is unsatisfiable at the moment the child is asked to close it rather than merely awkward. The checkable relation to write instead is that the other children sit in that branch's ancestry, which is readable off the branch.

**A package-labelled child's criteria may not require editing a repository-level file without the owner's say.** The package axis is the release boundary, so a package child carrying a `repo` edit puts two deliverables in one diff and one review. The child names the edit in its `## Technical notes` and asks on the branch, or the edit becomes a `repo`-labelled issue of its own; landing it in the package branch anyway is the owner's exception to grant, never the child's to assume. A sweep's own fix is the standing exception, per *The skill review is its own issue, not a branch's gate*.

## An epic child's blocker is its stack parent, not a wait

**`plugins/gh-solo/skills/pr-flow/workflows/plan.md` stops on an open `blockedBy`, and a child cut from that blocker's own branch tip is the exception.** Per *An epic's work is stacked, and the stack is the release train* in `AGENTS.md`, every child of an epic but the bottom one is cut from the branch below it and lands with the stack rather than before it, so the stop fires on the epic's normal shape.

**The stop's reasons are void in that shape.** The plan is written against a tree that already contains the blocker's work, so landing the blocker rewrites nothing; and not merging first is what the stack is for rather than an obstacle to it.

**The exception is that shape and nothing wider.** The blocking issue's branch must exist, must be the branch the new one is cut from, and must be the new pull request's `--base`. A blocker carrying no branch, or one the child is not stacked on, is an ordinary wait and the stop holds unchanged.

**Say whether it is the exception or an ordinary wait, and name the branch the child was cut from.** A run that claims the exception is then readable back off the pull request's base rather than taken on trust.

**Never clear the relation to get past the stop.** `blockedBy` is what records the stack's order, and removing it to satisfy a gate destroys the only typed record of which branch sits under which.

## Each epic's stack lives in one worktree of its own

**An epic gets one worktree, `.claude/worktrees/GHI-<epic-number>-<slug>`, and every branch of its stack is checked out there.** A child is a `git checkout` inside that worktree, never a `git worktree add` of its own. *The worktree trap* in `plugins/gh-solo/skills/pr-flow/workflows/stack.md` gives the reason: a sync or a rebase moves every branch in the stack, and git refuses to move a branch checked out in another worktree.

**The main checkout stays on `main` and holds no epic's stack.** Two epics can then be worked side by side, each in its own folder, without one's checkout pinning a branch the other's rebase needs to move.

**The epic's first child creates the worktree**, and every later child enters it. A new worktree carries no ignored files, so a package's `npm ci` runs there before its gates.

## The commit header format

No branch `{type}` vocabulary is recorded here, because the plugin's own is what this repository uses.

**A branch commit here carries its package label as a scope**, `fix(gh-solo): the description (#63)` and `docs(repo): the description (#84)`, where *Branch and commit type* in `plugins/gh-solo/skills/tracker/references/formats.md` leaves the header at `{type}: {description} (#{issue-number})`. That is an override under *Repository-specific conventions live in the repository* in `plugins/gh-solo/skills/pr-flow/SKILL.md`, not a second opinion about the plugin's rule, and the `commit_scope` key in *Settings* is what records it.

**The ban's reasons do not decide it here.** The value does repeat on a branch, and it costs nothing to: it is decided once by the issue's package label, and it buys a commit that names its package in any read crossing branches, which a repository shipping several packages has and a single-deliverable one does not. Squashing deletes it, which is why the pull request title carries it onto the trunk.

**The pull request title keeps the plugin's own scope rule, and a pushed header is never rewritten to match this record.**
