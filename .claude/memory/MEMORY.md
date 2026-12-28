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
  - The modules repo uses gitty (https://github.com/lmeadors/gitty) for branches and releases, with no `v` in tags and the version in a plain `VERSION` file (`X.Y.Z-dev`, gitty 1.12.0+). This repo's `VERSION` file and `X.Y/...` branches come from gitty too.
  - Work lands as one short branch and PR per step, not one long restructure branch. **Why:** the PR history is part of the demo.
  - Automation required: module PRs are tested before merge; live repo PRs get the Terraform plan as a comment; Dependabot keeps everything current.
  - Keep running costs as close to zero as possible. Prefer free tiers, and tear environments down when they are not in use.
- Partway through step 4 of `restructure-plan.md`. Paused 2026-12-23 because Larry could not sign in to Confluent; the login works again as of 2026-12-28.
  - Done: modules `0.1.0` released; `bootstrap/` merged but **not applied**. Nothing is deployed in AWS or Confluent.
  - The Cloud API key in `.envrc` still worked on 2026-12-28. Larry may replace it, so check which key to use before storing it in SSM.
  - Next, in order: (1) create the `development` and `production` GitHub environments, limited to `master`, with approval on production. Proposed, not yet approved, and must come before the bootstrap is applied. (2) Larry picks an AWS account and logs in; none was set up on the Mac on 2026-12-23, and an empty `AWS_PROFILE` in the shell breaks the AWS CLI. (3) Apply the bootstrap, following its README. (4) Write the plan, apply, up, and down workflows.
  - Larry declined an `aws_account_id` guard in the bootstrap, so confirm the account with `aws sts get-caller-identity` before applying.
  - The Confluent CLI was skipped while the login was broken. The Cloud API key with the REST API has covered every check so far.

## Reference
