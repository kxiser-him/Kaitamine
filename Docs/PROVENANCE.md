> Historical account supplied with the archive. The new audit checked public metadata separately. No fork is planned.

# Provenance of this repository

This document exists so nobody downstream mistakes this project for a real
`git fork` of an existing jailbreak tool. Be precise about this when you
publish it.

## What actually happened

1. Public web search and `GET` requests were used to read GitHub's rendered
   HTML for a handful of repositories (opa334/Dopamine, and others named by
   the project owner). This returned README text, star/license badges, and
   top-level folder names — **not** raw source files, not git history, not
   commit diffs.
2. No `git clone`, `git fork`, or GitHub API write operation occurred. The
   build environment this project was generated in has outbound network
   access disabled for its command-line tools.
3. Every `.swift`/`.md` file under `Sources/`, `Tests/`, and most of `Docs/`
   in this repository is original text, written from scratch to match the
   *publicly described* architecture of those projects (e.g. "a rootless
   jailbreak keeps its payload under `/var/jb`", "package managers use a
   debrepo-style index") rather than transcribed from any upstream file.

## What you need to do to make this a real fork

On a machine with real GitHub access:

```bash
# 1. Fork via GitHub's UI (preserves fork relationship + network graph),
#    then clone your fork:
git clone https://github.com/<you>/Dopamine.git upstream-dopamine
cd upstream-dopamine
git remote add upstream https://github.com/opa334/Dopamine.git
git fetch upstream

# 2. Bring this scaffold in as a sibling directory or a new branch,
#    e.g. `research/ios27-scaffold`, so upstream's real licensed files
#    and this project's original files stay clearly distinguishable
#    in git history:
git checkout -b research/ios27-scaffold
# copy this project's Sources/, Docs/, Tests/ in, commit separately
# from any upstream file you decide to vendor in.

# 3. For every upstream file you actually copy in, preserve its original
#    header/license comment, and add a line to
#    Docs/LICENSE_AUDIT.md's per-file ledger.
```

Until that's done, refer to this as "a from-scratch non-exploit jailbreak
infrastructure scaffold, architecturally modeled on Dopamine et al.," not as
"a fork of Dopamine," in any README or public-facing text — the distinction
matters both legally (attribution should track what was actually copied) and
for setting correct expectations with contributors.
