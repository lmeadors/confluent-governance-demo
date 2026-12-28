# ERRORS.md

Log of skill defects and runtime failures for this repo, so they aren't silently rediscovered/refixed.

Add an entry when:
- A skill run fails or produces wrong output because of bad input, an edge case, or unexpected data — note what happened and how it was resolved.
- A defect is found in a SKILL.md's own instructions/logic (not a one-off bad input) — note what was wrong and the fix (or link to the commit that fixed it).

Format:

```
## YYYY-MM-DD — <plugin/skill name>
**What happened:** ...
**Cause:** ...
**Fix/resolution:** ...
```

Newest entries at the top.

## 2026-12-23 — gitty (`gitty r`)
**What happened:** in a throwaway clone, `gitty r` ran `git checkout None`, then committed and tagged a release on `main` without creating the release branches.
**Cause:** the clone's `origin/HEAD` pointed at a task branch, so gitty did not recognize `main` as trunk, and carried on instead of stopping.
**Fix/resolution:** fix is in https://github.com/lmeadors/gitty/pull/22 (merged 2026-12-23, and live in the local gitty checkout). Still run `check-release.sh` (modules repo) before pushing a tag.
