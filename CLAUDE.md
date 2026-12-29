# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Sample Terragrunt/Terraform project that creates multiple Confluent Cloud environments (development, test, production). Each gets a Kafka cluster, schema registry, service account, API keys, one topic, and one Avro schema.

This is a demonstration, not real infrastructure. Nothing is deployed and every environment is throwaway: the process being shown matters more than the environments.

**A restructure is in progress.** `restructure-plan.md` describes the target and tracks status: this repo (renamed from `terraform-samples` to `confluent-governance-demo`) becomes the live repo, and modules move to `confluent-governance-demo-modules`. Release `1.2.0` (tag and `1.2/...` branches) preserves the old layout. The rest of this file describes the current layout. Do not extend the current layout with new features, and update this file as each step of the plan lands.

## Commands

`.terraform-version` and `.terragrunt-version` pin the tool versions. [mise](https://mise.jdx.dev) reads both, but only after a one-time `mise settings add idiomatic_version_file_enable_tools terraform` and the same for `terragrunt`; then run `mise install` from the repo root. Keep `.terraform-version` the same as in the modules repo.

Run Terragrunt from an environment's component directory, not the repo root:

```shell
cd development/confluent-cloud   # or test/, production/
terragrunt validate
terragrunt plan
terragrunt apply                 # creates real, billable Confluent Cloud resources
```

Formatting: `terraform fmt -recursive modules` for `.tf` files; `terragrunt hcl fmt` for `.hcl` files (`terragrunt hclfmt` on versions before the CLI redesign).

`bootstrap/` is part of the new layout: plain Terraform for the AWS state bucket and CI roles, applied by hand. Test it with `terraform init -backend=false && terraform test` from that directory; its README covers setup.

`governance/` is also part of the new layout. `.github/workflows/plan.yml` comments each PR with its plan, and `apply.yml` applies it on merge or destroys the environment if it should be down. To plan locally, run `terragrunt plan -lock=false` in a unit's directory, with `CONFLUENT_CLOUD_API_KEY`, `CONFLUENT_CLOUD_API_SECRET`, and an AWS login set. Whether an environment should exist is set in `governance/<env>/status.hcl`; change that file in a PR of its own. While it says down, `governance/root.hcl` makes Terragrunt skip applies. Prefer Terragrunt's own features to scripts in the workflows. Each domain has a `<domain>-access` and a `<domain>-handoff` unit, which take the domain name from their directory; what they share is in `governance/access.hcl` and `governance/handoff.hcl`.

`domains/<domain>/<env>/<topic>/` holds the domains' own units, which share `domains/root.hcl`. Both workflows run each team in its own job with its own AWS role, and refuse a PR that changes more than one team. A domain plan needs the keys governance writes to SSM, so while the environment is down domain units are only validated.

The old layout has no automated tests. `test/` is a deployment environment, not a test suite. This repo has no releases: `master` is what is live, and each unit pins a module version. Use plain git branches, not gitty. The `1.x` tags and branches are the old layout's history; keep them.

The module requires `confluent_cloud_api_key` and `confluent_cloud_api_secret`, which nothing in the repo sets. Supply them as `TF_VAR_confluent_cloud_api_key` and `TF_VAR_confluent_cloud_api_secret` (`.envrc` is gitignored).

## Architecture

Inputs merge from three levels, with later ones winning:

1. `global.hcl`: defaults for all environments
2. `<env>/environment.hcl`: sets `environment`, which becomes the Confluent environment's display name
3. `<env>/confluent-cloud/terragrunt.hcl`: component inputs and per-environment overrides

`global.hcl` also generates the provider blocks, provider version pins, and backend config. Change provider versions there, not in the module. The module is therefore not runnable with plain `terraform`.

`modules/tf-confluent-cloud` is the root module: it creates the Confluent environment and cluster, then calls the nested `clickstream` module, which owns the service account, role bindings, API keys, topic, and schema. `clickstream` does not receive cluster IDs as inputs. It looks the environment and cluster up through data sources by display name. The cluster name `"main"` is hardcoded in both modules and must match. The `depends_on` on the module call is required, because the lookups fail until both exist.

`clickstream/topics.tf` loads the schema with a path relative to the root module's working directory (`clickstream/schema/...`), not `path.module`.

### Adding a per-environment setting

Each value must be threaded through every layer:

1. Declare it in `modules/tf-confluent-cloud/variables.tf`
2. If `clickstream` uses it, declare it in `clickstream/variables.tf` and pass it in the `module "clickstream"` block in `modules/tf-confluent-cloud/main.tf`
3. Set the default in `global.hcl`
4. Override it in `<env>/confluent-cloud/terragrunt.hcl`

### State

State is local, written to `<env>/confluent-cloud/terraform.tfstate` and gitignored. It contains API secrets and exists only on the machine that ran the apply. Run `terragrunt destroy` before deleting it, or the resources are orphaned and keep costing money.

## Known issues

Both go away with the restructure, so do not fix them separately.

- `user_event_topic_config` is never passed to `clickstream`, so production's `partitions_count = 10` has no effect and every environment gets 1 partition (contrary to the README).
- `confluent_kafka_topic.user_event` lists itself in `depends_on`, a self-reference that Terraform should reject.

## Memory & error tracking

This repo tracks its own memory and error log in-repo instead of the global `~/.claude/.../memory/` auto-memory system:
- `.claude/memory/MEMORY.md` — durable facts about the user, feedback on working style, project context, and references. Write here instead of the home-directory memory store when working in this repo.
- `.claude/memory/ERRORS.md` — defects found in skills/code and notable runtime failures, so they aren't silently rediscovered.

@.claude/memory/MEMORY.md
