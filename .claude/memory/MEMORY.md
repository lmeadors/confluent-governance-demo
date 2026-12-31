# MEMORY.md

Project-local memory for this repo. This replaces the global `~/.claude/.../memory/` store for work done here — write durable facts, feedback, and context to this file (not the home-directory memory system) so they travel with the repo.

Keep entries short. Group under the headings below; add a heading if a new category is needed. For feedback/project entries, include a brief **Why:** so future readers can judge whether it still applies.

## User

## Feedback

- Process, not outcome: do not weigh rebuild or migration cost when choosing an approach. **Why:** environments are short-lived and rebuilding them is what the demo does.
- Keep `CLAUDE.md` correct as the project changes. **Why:** it was created 2026-12-21 and should not drift from the restructure.

## Project

- Restructure planned 2026-12-21; `restructure-plan.md` has the details and status. **Why:** the current repo mixes modules and state; versioning and scope are the two things to manage better.
  - This is a demonstration repo, not real infrastructure. The process is what matters; environments are throwaway and normally down.
  - Two repos: shared modules (both teams), and one live repo holding both governance and domain. Combining the two teams is a demo simplification; real life would use a separate live repo per team, and the docs must say so. Development and production only; `test` can come later.
  - Domain teams create topics and schemas, using credentials the governance team scopes to only the resources they can manage.
  - Domains are `customers`, `products`, and `orders` (decided 2026-12-22); `orders` reads the other two through read grants that governance issues. `clickstream` is dropped. **Why:** an isolated domain shows only half of governance; controlled sharing is the more realistic part.
  - State goes in S3, and governance hands credentials to domains through SSM Parameter Store. **Why:** CI cannot read local state or a local file. Demo shortcuts must be VERY CLEARLY documented as NOT how it should work in real life, because people copy samples.
  - Basic clusters with prefixed ACLs, not RBAC on Standard. This repo becomes the live repo, renamed `confluent-governance-demo`; modules go in a new public repo, `confluent-governance-demo-modules`.
  - The modules repo uses gitty (https://github.com/lmeadors/gitty) for branches and releases, with no `v` in tags and the version in a plain `VERSION` file (`X.Y.Z-dev`, gitty 1.12.0+). This repo stopped using gitty and dropped its `VERSION` file (decided 2026-12-29). **Why:** it holds live environments, so there is nothing to release.
  - Work lands as one short branch and PR per step, not one long restructure branch. **Why:** the PR history is part of the demo.
  - Automation required: module PRs are tested before merge; live repo PRs get the Terraform plan as a comment; Dependabot keeps everything current.
  - Topics get 1 partition in development and 2 in production (decided 2026-12-29). **Why:** 10 are free per Basic cluster on this Confluent organization's older billing model. Stay on this organization; a new one would be on the newer model.
  - Keep running costs as close to zero as possible. Prefer free tiers, and tear environments down when they are not in use.
- `restructure-plan.md` tracks what is done and what is left.
  - Schemas become numbered files that never change, and one `topics` map per domain and environment replaces a folder per topic (decided 2026-12-31; the plan has the design). **Why:** consumers need something concrete to pin, and Larry wants simplicity and clarity.
  - Support 2 minor versions of the modules, 3 at most. **Why:** Larry will not maintain more.
  - The modules may recommend a schema compatibility rule, but must not force one.
  - The bootstrap was applied 2026-12-28 and its state is in S3. The AWS profile is `lmeadors-login`, set in `.envrc`. It is a browser login that expires: rerun `aws login --profile lmeadors-login --region us-west-2` when AWS commands fail. **Why:** the old long-lived access keys were deleted 2026-12-31.
  - The bootstrap does not check which AWS account it is in (Larry declined a guard), so run `aws sts get-caller-identity` before applying it.
  - Environments go up and down through a `status.hcl` file changed by PR, not by separate up and down workflows (decided 2026-12-28).
  - All three domains and their topics were added to development and production on 2026-12-29. Whether each is up now is in its `governance/<env>/status.hcl`.
  - Since 2026-12-31 governance's units pin modules `0.5.0` in both environments; the domains' topics pin `0.1.0`.
  - Confluent bills all data transfer ($0.13/GB), even though the clusters and partitions are free. The boundary check uses a little.
  - Larry dislikes large shell scripts in the workflows. Use Terragrunt's and GitHub's own features first.

## Reference
