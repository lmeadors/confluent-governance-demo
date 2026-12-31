# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

A demonstration of how a governance team and several domain teams share Confluent Cloud, using Terraform, Terragrunt, and GitHub Actions. This is the live repo; the Terraform modules are in `confluent-governance-demo-modules`, and each unit here pins a version of them.

This is a demonstration, not real infrastructure. Every environment is throwaway: the process being shown matters more than the environments. `restructure-plan.md` has the design and tracks what is done. Update this file as each step of the plan lands.

## Commands

`.terraform-version` and `.terragrunt-version` pin the tool versions. [mise](https://mise.jdx.dev) reads both, but only after a one-time `mise settings add idiomatic_version_file_enable_tools terraform` and the same for `terragrunt`; then run `mise install` from the repo root. Keep `.terraform-version` the same as in the modules repo.

Never apply from a laptop, except for `bootstrap/`. Merging a PR applies it.

Formatting: `terragrunt hcl fmt` for `.hcl` files; `terraform fmt -recursive bootstrap` for `.tf` files.

`bootstrap/` is plain Terraform for the AWS state bucket and CI roles, applied by hand. Test it with `terraform init -backend=false && terraform test` from that directory; its README covers setup.

## Architecture

`.github/workflows/plan.yml` comments each PR with its plan, and `apply.yml` applies it to development on merge, or destroys development if it should be down. `apply-production.yml` does the same for production, once approved. These files only say when to run; the logic is in the modules repo's reusable workflows, pinned here by commit. To test a change to them, point a PR here at a commit on a branch there. To plan locally, run `terragrunt plan -lock=false` in a unit's directory, with `CONFLUENT_CLOUD_API_KEY`, `CONFLUENT_CLOUD_API_SECRET`, and an AWS login set. Whether an environment should exist is set in `governance/<env>/status.hcl`; change that file in a PR of its own. While it says down, `governance/root.hcl` makes Terragrunt skip applies. Prefer Terragrunt's own features to scripts in the workflows. Each domain has a `<domain>-access` and a `<domain>-handoff` unit, which take the domain name from their directory; what they share is in `governance/access.hcl` and `governance/handoff.hcl`.

`domains/<domain>/<env>/<topic>/` holds the domains' own units, which share `domains/root.hcl`. Both workflows run each team in its own job with its own AWS role, and refuse a PR that changes more than one team. A domain plan needs the keys governance writes to SSM, so while the environment is down domain units are only validated.

State is in S3, one file per unit. It contains API secrets.

This repo has no releases: `master` is what is live. Use plain git branches, not gitty. The `1.x` tags and branches are the history of the sample this repo used to hold; keep them.

## Memory & error tracking

This repo tracks its own memory and error log in-repo instead of the global `~/.claude/.../memory/` auto-memory system:
- `.claude/memory/MEMORY.md` — durable facts about the user, feedback on working style, project context, and references. Write here instead of the home-directory memory store when working in this repo.
- `.claude/memory/ERRORS.md` — defects found in skills/code and notable runtime failures, so they aren't silently rediscovered.

@.claude/memory/MEMORY.md
