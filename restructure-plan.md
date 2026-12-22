# Restructure plan

Status: draft for review. The assumptions in step 2 have been tested; nothing has been built yet.

## Goals

- **Versioning:** each environment pins a module version, so a module change reaches production only when production's version is bumped.
- **Scope:** a domain team can create its own topics and schemas, and nothing else, using credentials issued by a governance team.
- **Automation:** modules are tested before merge, every live change shows its plan on the PR, and dependencies stay current.
- **Cost:** as close to zero as possible.

The process is the point of this repo; the environments are throwaway props for it. They are normally down: bring one up, show a process, and destroy it. Only the bootstrap (state bucket, roles, budget alert) and the stored Cloud API key stay.

## Processes to demonstrate

The README is organized around these, each as a short walkthrough:

1. **Onboard a domain:** governance creates its prefix, access, and keys, then hands them over.
2. **Add a topic and schema:** the domain does this alone, within its prefix.
3. **Hit the boundary:** the domain tries something outside its prefix and is refused.
4. **Release a module:** change it, test it on a PR, tag it, and adopt it in development while production stays put.
5. **Promote:** bump production to the version already proven in development.
6. **Patch an older version:** development is on 0.2 and production is still on 0.1. Fix 0.1, release `0.1.1` to production, and merge the fix forward.
7. **Tear down:** destroy domain units first, then governance.

## Decisions

- Two public repositories: `confluent-governance-demo` (this repo, renamed) for live configuration, and `confluent-governance-demo-modules` (new).
- The modules repo uses [gitty](https://github.com/lmeadors/gitty), because consumers choose when to upgrade and older versions may need patches. The live repo is trunk-based, because each environment has only one live configuration.
- Governance and domain configuration share the live repo. **Demo only.**
- State lives in S3. CI cannot plan against state on a laptop.
- Governance hands credentials to domains through AWS SSM Parameter Store. This replaces the local file, which CI could not read.
- Environments are `development` and `production`. `test` can be added later.
- Clusters are Basic, with prefixed ACLs for topic access. Basic clusters do not support topic-level role bindings.
- Everything runs in `us-west-2`. The region is set in one place per team and is not important: changing it means a rebuild, which is routine here.
- Merging applies development automatically if it is up. Production, if up, waits for approval in GitHub. Merging never brings up an environment that is down.

## Likely objections

- **"This is a lot of machinery for one topic."** Yes. The topic is a placeholder; the subject is how two teams change shared infrastructure safely.
- **"One live repo undermines the two-team story."** The boundary is the credentials, not the repo. Confluent refuses an out-of-scope request whatever repo it comes from. What one repo does weaken is CI isolation, which is listed under demo shortcuts.
- **"Why not Terraform workspaces, or one state per environment?"** Separate units give each change a small blast radius and let governance and domain use different credentials.
- **"Why Terragrunt?"** Each unit needs its own backend, provider block, and version pin. Terragrunt generates the first two instead of repeating them.
- **"A module tag in development proves nothing if development was down."** Correct. Merged is not the same as applied, so the promotion walkthrough starts by bringing development up.

## Modules repo

| Module               | Used by    | Creates                                                                     |
|----------------------|------------|-----------------------------------------------------------------------------|
| `platform`           | governance | environment, Basic cluster, admin service account and its Kafka API key     |
| `domain-access`      | governance | one domain's service account, prefixed ACLs, subject role binding, API keys |
| `credential-handoff` | governance | encrypted SSM parameters holding what one domain needs in one environment   |
| `topic`              | domain     | one topic and its value schema                                              |

- Nothing is hardcoded to a domain or environment. Region, cluster name, prefix, and partition count are inputs.
- `topic` takes the schema as text, so `.avsc` files stay with the domain.
- `topic` validates limits such as maximum partitions. This is guidance only: a team could bypass the module.
- Modules pin exact provider versions in their `.tf` files, but do not configure the providers. `topic` also pins the AWS provider, although it creates nothing in AWS, because the domain's generated provider block uses it and Dependabot cannot see versions inside generated blocks. Provider upgrades are then tested, released, and promoted like any other module change.
- One version covers the whole repo, starting at `0.1.0`.

### PR checks

For each module: `terraform fmt -check`, `terraform validate`, `tflint`, and `terraform test` with mocked providers. These need no credentials and create nothing, so they also work on PRs from forks and Dependabot.

Mocks cannot show that Confluent accepts a configuration. The first real test is the development apply. A manually started apply-and-destroy test can be added later.

Checks run on PRs to `main` and to every `x.y/main`.

### Releases

- `gitty t <name>` starts a task branch, which reaches `main` or an `x.y/main` through a PR.
- `gitty r` creates the release. Merging a PR does not release; pushing the version tag does, using the `git push --atomic` form from gitty's docs.
- Tags have no `v` prefix: `0.1.0`, not `v0.1.0`.
- A one-line `VERSION` file holds the version, `X.Y.Z-dev` between releases (such as `0.1.0-dev`) and `X.Y.Z` on a release. Needs gitty 1.12.0 or later.
- A release check confirms that the tag matches `VERSION` and that the tagged commit is on the matching `x.y/releases` branch.
- A repository rule prevents version tags from being moved or deleted, because every environment trusts them.
- `gitty r` commits version bumps directly to `main`, `x.y/main`, and `x.y/releases`. The rule that requires PRs needs a bypass for the maintainer, used only for releases.
- Fixes to an older version merge forward to newer ones, never backward.

## Live repo

```
confluent-governance-demo/
├── README.md
├── .github/
│   ├── dependabot.yml
│   └── workflows/                    # plan, apply, up, down
├── bootstrap/                        # applied once, by hand
├── governance/
│   ├── root.hcl                      # provider uses the Cloud API key
│   ├── development/
│   │   ├── platform/terragrunt.hcl
│   │   └── clickstream-access/terragrunt.hcl
│   └── production/                   # same units
├── domains/
│   └── clickstream/
│       ├── root.hcl                  # provider uses only the scoped keys
│       ├── development/
│       │   └── user-event/
│       │       ├── terragrunt.hcl
│       │       └── schema.avsc
│       └── production/               # same units
└── examples/
    └── scope-violation/              # expected to fail
```

Each unit has its own state and pins its module version:

```hcl
terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//topic?ref=0.1.0"
}
```

Each environment has its own schema file, so a schema change is promoted from development to production like any other change.

### Rules that keep the boundary real

1. Governance and domain never share a parent config.
2. Domain units never use a Terragrunt `dependency` on governance, because that reads governance state, which contains admin keys. Dependencies within governance are fine, but need mock outputs for `plan` and `validate`, or `clickstream-access` cannot be planned before `platform` exists.
3. The cluster admin key is never handed to a domain.
4. Each domain's AWS roles can read only that domain's SSM path and state.
5. One PR changes one team's configuration. A check enforces this, because a domain plan cannot see governance changes that have not been applied.

### Access granted to a domain

- **Prefix:** `clickstream.`, including the dot, so it does not also match a name like `clickstream2`. The topic becomes `clickstream.user_event`.
- **Topics:** prefixed ACLs for create, delete, describe, alter, and reading and changing configuration.
- **Schemas:** `ResourceOwner` on subjects matching `clickstream.*`, replacing today's `subject=*`.
- **Keys:** a separate service account and keys for each environment, so development keys do not work in production.

### Credentials

- Governance writes each domain's cluster and schema registry IDs, endpoints, and scoped keys to `/clickstream/<environment>/`. The IDs and endpoints are included because looking them up requires a Cloud API key.
- The domain's `root.hcl` generates a provider block that reads those parameters. It works the same way locally and in CI.
- The Confluent Cloud API key is stored by hand, once, under `/governance/`.
- GitHub logs in to AWS with OIDC. No credentials are stored in GitHub.

### Bootstrap

A small unit applied once from a laptop: the S3 bucket (versioned, encrypted, private), the GitHub OIDC provider, the plan and apply roles, and a budget alert. Its own state moves into the bucket after the first apply. An AWS account can have only one GitHub OIDC provider, so check for an existing one first.

Apply roles are separate for each team and environment, and can be assumed only from the matching GitHub environment. That is what makes production approval enforceable.

## Automation in the live repo

### On a PR

- Plan every affected unit, using a role that cannot write state or parameters. Plans run without a state lock, since locking writes to the bucket.
- Post one comment and update it on each push. List destroys and replacements first, then a collapsed full plan for each unit.
- If the environment is down, say so at the top of the comment. Governance plans then show everything being created. Domain units are only validated, because the credentials they need do not exist.
- Check that production's module version is not newer than development's. This allows a patch to an older version. It does not prove that either version was applied in development.
- Check that planned topic names start with the domain's prefix, because Confluent refuses them only on apply. This gives earlier feedback; Confluent's refusal is still the real control.
- Skip `examples/scope-violation`, which is run by hand.
- PRs from forks get no credentials and no plan.

### On merge

- Apply development, then wait for approval and apply production. Skip any environment that is down, so merging a Dependabot PR never starts one.
- Make a fresh plan first and compare its resource actions with a fingerprint stored in the PR comment. Stop if they differ. This catches a different set of changes, not a different value inside the same change.
- Block direct pushes to the default branch, because they would have no reviewed plan. A solo maintainer cannot approve their own PR, so require passing checks rather than an approving review.
- Allow only one apply at a time per environment.

### On demand

- **Up:** creates an environment from what is on the default branch, governance first, then domain units.
- **Down:** destroys it in the reverse order, then confirms that no resources remain in state.
- Both are started by hand. Up for production needs the same approval as an apply.

### Public output

The repos are public, so plan comments and workflow logs are too. Terraform masks sensitive values, but IDs and endpoints are visible. Saved plan files can contain secrets in plain text, so **never upload them as artifacts**.

## Dependabot

| Repo    | Watches                                 | Result                                                      |
|---------|-----------------------------------------|-------------------------------------------------------------|
| modules | provider versions, GitHub Actions       | PR runs the module tests                                    |
| live    | module tags in `development`            | PR shows the development plan                               |
| live    | module tags in `production`, separately | PR shows the production plan; blocked while newer than development |
| live    | GitHub Actions, bootstrap providers     | PR runs the usual checks                                    |

- It proposes the newest module version, so a patch to an older version is likely to need a manual bump. To confirm in step 6.
- In the modules repo it watches only `main` by default. Older versions get provider updates only if they are added to its configuration.
- Its PRs do not receive normal Actions secrets. This design stores none, but it does rely on OIDC working for those PRs.
- Terraform and Terragrunt versions are pinned in the repos and bumped by hand unless we find a supported way to automate it.

## Cost

Expected: a few cents a month on AWS, and nothing on Confluent while the clusters are idle.

- Use Basic clusters and Stream Governance Essentials only.
- Use standard SSM parameters with the default AWS key. Avoid Secrets Manager and customer-managed KMS keys, which have monthly fees.
- Use S3's own lock file rather than a DynamoDB table.
- Set a low AWS budget alert, around $2.
- Never create real infrastructure on a schedule.

## Demo shortcuts to document

This table goes near the top of the README:

| This demo                                                  | Real life                                                           |
|------------------------------------------------------------|---------------------------------------------------------------------|
| Governance and domain share one repo                       | One live repo per team, each with its own reviewers                 |
| Anyone who can push a branch can run plans for either team | Each repo can assume only its own team's roles                      |
| PR plans use the Cloud API key, which has admin rights     | Plans use a read-only key                                           |
| One AWS account holds everything                           | Separate accounts for production and non-production                 |
| One person writes, approves, and applies every change      | Separate reviewers and approvers                                    |
| Keys are long-lived and not rotated                        | Keys are rotated on a schedule                                      |
| Partition and retention limits live only in the module     | A policy check in the pipeline enforces them on every plan          |

## Steps

### 1. Prepare

- [x] Run `gitty r` on `master` to close out the old layout as `1.2.0`, so it stays easy to find.
- [x] Rename this repo to `confluent-governance-demo`.
- [ ] Create the modules repo.
- [ ] Install `terraform` and `terragrunt`, and pin their versions.

### 2. Test the assumptions

Done on 2026-12-21 in a throwaway Basic cluster in `us-west-2`, with Confluent provider 2.97.0. All three hold, so the design stands:

- [x] A schema subject role binding works beside a Basic cluster, and is enforced. Writing to `clickstream.*` succeeded, and writing to `finance.*` returned 403.
- [x] The Confluent provider manages topics and schemas with only the scoped keys and no Cloud API key.
- [x] The six ACLs (create, delete, describe, alter, describe configs, alter configs) are enough to create, change, and delete a topic. Creating `finance.user_event` returned 403.

What the test also showed:

- An out-of-scope schema is refused during the plan, but an out-of-scope topic plans cleanly and is refused only on apply. A PR would therefore look fine and fail after merging, so the plan workflow should check topic names against the domain's prefix.
- Bringing up governance takes several minutes, mostly waiting for role bindings and API keys to take effect.

### 3. Build the modules

- [ ] Add the PR checks and Dependabot first, so every module arrives through a tested PR.
- [ ] Add the four modules, one PR each, with tests and a short README.
- [ ] Release `0.1.0` with `gitty r`, using gitty 1.12.0 or later.

### 4. Build development

- [ ] Apply the bootstrap and store the Confluent Cloud API key in SSM.
- [ ] Add the plan, apply, up, and down workflows.
- [ ] Confirm that a Dependabot PR can log in to AWS with OIDC. If not, its PRs need another way to get credentials.
- [ ] Add `platform` and `clickstream-access` in one PR, then `user-event` in another.
- [ ] Remove the old `modules/`, `global.hcl`, environment directories, and `setup.py`.

### 5. Prove the boundary

- [ ] With the clickstream keys, try to create a topic outside the prefix. It must be refused.
- [ ] Try to register a schema outside the prefix. It must be refused.
- [ ] With a clickstream role, try to read governance's SSM path and state. It must be refused.

### 6. Build production and prove versioning

- [ ] Add production with 10 partitions, and confirm that the topic has 10.
- [ ] Try the development keys against production. They must be refused.
- [ ] Release `0.2.0` with a small, visible change. Confirm that Dependabot opens separate PRs for development and production. Merge the development bump, confirm that production's plan shows no changes, then promote.
- [ ] Before promoting, release `0.1.1` from `0.1/main`, apply it to production, and merge the fix forward to `main`.

### 7. Document

- [ ] Rewrite the README around the processes above, linking to the real PRs that show each one. Follow each walkthrough from a clean start to confirm it works as written.
- [ ] Update `CLAUDE.md` as each step lands, and add one to the modules repo.
- [ ] Implement the items worth keeping from `proposed-claude-changes.md`, then delete that file and this one.
- [ ] Take both environments down, bring them up from the workflows, and take them down again.

The two bugs listed in `CLAUDE.md` (the ignored partition count and the topic that depends on itself) go away with the old module, so they need no separate fix.
