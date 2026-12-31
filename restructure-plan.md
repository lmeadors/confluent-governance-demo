# Restructure plan

Status: development and production are built and have both been up, with all three domains and their topics. Whether each is up now is in its `status.hcl`. The unticked steps below are what is left.

## Goals

- **Versioning:** each environment pins a module version, so a module change reaches production only when production's version is bumped.
- **Scope:** a domain team can create its own topics and schemas, and read another domain's topics only where governance has granted it, using credentials issued by a governance team.
- **Automation:** modules are tested before merge, every live change shows its plan on the PR, and dependencies stay current.
- **Cost:** as close to zero as possible.

The process is the point of this repo; the environments are throwaway props for it. They are normally down: bring one up, show a process, and destroy it. Only the bootstrap (state bucket, roles, budget alert) and the stored Cloud API key stay.

## Domains

Three domains that share data, so the demo shows governance controlling the sharing, not only the isolation:

| Domain      | Owns                                                     | Reads                                    |
| ----------- | -------------------------------------------------------- | ---------------------------------------- |
| `customers` | `customers.customer`: compacted, one record per customer | nothing                                  |
| `products`  | `products.product`: compacted, the catalog               | nothing                                  |
| `orders`    | `orders.order_placed`: events                            | `customers.customer`, `products.product` |

- Data flows one way, into `orders`. More grants can be added later as walkthroughs of their own.
- `orders` starts with only the `customers.customer` grant. Adding `products.product` is the "request read access" walkthrough, so it happens through a real PR.
- A compacted entity topic next to an event topic shows the `topic` module handling more than one shape.

## Processes to demonstrate

The README is organized around these, each as a short walkthrough:

1. **Onboard a domain:** governance creates its prefix, access, and keys, then hands them over.
2. **Add a topic and schema:** the domain does this alone, within its prefix.
3. **Request read access:** `orders` asks to read `products.product`. Governance grants it in a PR, and `orders` can then read the topic and its schema but not write them.
4. **Hit the boundary:** a domain tries to create outside its prefix, or read a topic it was not granted, and is refused.
5. **Release a module:** change it, test it on a PR, tag it, and adopt it in development while production stays put.
6. **Promote:** bump production to the version already proven in development.
7. **Patch an older version:** development is on 0.2 and production is still on 0.1. Fix 0.1, release `0.1.1` to production, and merge the fix forward.
8. **Bring an environment up or down:** one PR changes its status file. Down destroys domain units first, then governance.
9. **Remove a domain:** the domain deletes its topics in one PR, then governance deletes its access in another.

## Decisions

- Two public repositories: `confluent-governance-demo` (this repo, renamed) for live configuration, and `confluent-governance-demo-modules` (new).
- The modules repo uses [gitty](https://github.com/lmeadors/gitty), because consumers choose when to upgrade and older versions may need patches. The live repo is trunk-based, because each environment has only one live configuration.
- Governance and all three domains share the live repo. **Demo only.**
- The old `clickstream` domain is dropped. It shared no data, and clickstream collection is usually handled by off-the-shelf tools rather than modeled as a governed domain.
- State lives in S3. CI cannot plan against state on a laptop.
- Governance hands credentials to domains through AWS SSM Parameter Store. This replaces the local file, which CI could not read.
- Environments are `development` and `production`. `test` can be added later.
- Clusters are Basic, with ACLs for topic access. Basic clusters do not support topic-level role bindings. All three domains share one cluster per environment.
- Everything runs in `us-west-2`. The region is set in one place per team and is not important: changing it means a rebuild, which is routine here.
- Merging applies development automatically if it is up. Production, if up, waits for approval in GitHub.
- A file in git says whether each environment should be up, so bringing one up or down is a reviewed PR. No other change brings an environment up.

## Likely objections

Answered in the [README](README.md#fair-questions). One is about the process itself:

- **"A module tag in development proves nothing if development was down."** Correct. Merged is not the same as applied, so the promotion walkthrough starts by bringing development up.

## Modules repo

| Module               | Used by    | Creates                                                                              |
| -------------------- | ---------- | ------------------------------------------------------------------------------------ |
| `platform`           | governance | environment, Basic cluster, admin service account and its Kafka API key              |
| `domain-access`      | governance | one domain's service account, ACLs, subject role bindings, read grants, and API keys |
| `credential-handoff` | governance | encrypted SSM parameters holding what one domain needs in one environment            |
| `topic`              | domain     | one topic and its value schema                                                       |

- Nothing is hardcoded to a domain or environment. Region, cluster name, prefix, read grants, topic config, and partition count are inputs.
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
│   └── workflows/                    # when to plan and apply; the rest is in the modules repo
├── bootstrap/                        # applied once, by hand
├── governance/
│   ├── root.hcl                      # provider uses the Cloud API key
│   ├── access.hcl                    # shared by the -access units
│   ├── handoff.hcl                   # shared by the -handoff units
│   ├── development/
│   │   ├── status.hcl                # should this environment be up?
│   │   ├── platform/terragrunt.hcl
│   │   ├── customers-access/terragrunt.hcl
│   │   ├── customers-handoff/terragrunt.hcl
│   │   ├── products-access/terragrunt.hcl
│   │   ├── products-handoff/terragrunt.hcl
│   │   ├── orders-access/terragrunt.hcl   # includes the read grants
│   │   └── orders-handoff/terragrunt.hcl
│   └── production/                   # same units
├── domains/
│   ├── root.hcl                      # provider uses only the domain's scoped keys
│   ├── customers/
│   │   ├── development/
│   │   │   └── customer/
│   │   │       ├── terragrunt.hcl
│   │   │       └── schema.avsc
│   │   └── production/               # same units
│   ├── products/                     # product/, same shape
│   └── orders/                       # order-placed/, same shape
└── examples/
    └── check_boundary.py             # what orders can and cannot do
```

Each unit has its own state and pins its module version:

```hcl
terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//topic?ref=0.1.0"
}
```

Each domain has two governance units: `-access` creates its account and keys in Confluent, and `-handoff` writes them to SSM. They are separate because each unit runs one module.

Each environment has its own schema file, so a schema change is promoted from development to production like any other change.

`domains/root.hcl` takes the domain name from the directory path, so the three domains share one parent config without sharing credentials: each unit reads only its own domain's parameters.

### Rules that keep the boundary real

1. Governance and domains never share a parent config.
2. Domain units never use a Terragrunt `dependency` on governance or on another domain, because that reads their state, which contains keys. Dependencies within governance are fine, but need mock outputs for `plan`, `validate`, and `destroy`, or a unit cannot be planned before `platform` exists or destroyed again after it is gone. Never for `apply`.
3. The cluster admin key is never handed to a domain.
4. Each domain's AWS roles can read only that domain's SSM path and state.
5. One PR changes one team's configuration: governance, or a single domain. A check enforces this, because a domain plan cannot see governance changes that have not been applied.

### Access granted to a domain

- **Prefix:** `<domain>.`, including the dot, so `orders.` does not also match a name like `orders2`.
- **Own topics:** prefixed ACLs for create, delete, describe, alter, reading and changing configuration, read, and write.
- **Own consumer groups:** a prefixed READ ACL on groups starting with `<domain>.`.
- **Own schemas:** `ResourceOwner` on subjects matching `<domain>.*`, replacing today's `subject=*`.
- **Read grants:** for each granted topic, a literal READ ACL on the topic and `DeveloperRead` on its `<topic>-value` subject. Nothing else from the owning domain becomes visible.
- **Keys:** a separate service account and keys for each domain and environment, so development keys do not work in production and one domain's keys do not work for another.

### Credentials

- Governance writes each domain's cluster and schema registry IDs, endpoints, and scoped keys to `/domains/<domain>/<environment>/`. The IDs and endpoints are included because looking them up requires a Cloud API key.
- `domains/root.hcl` generates a provider block that reads those parameters. It works the same way locally and in CI.
- The Confluent Cloud API key is stored by hand, once, under `/governance/`. The workflows read it from there and pass it to the provider through environment variables.
- GitHub logs in to AWS with OIDC. No credentials are stored in GitHub.

### Bootstrap

A small unit applied once from a laptop: the S3 bucket (versioned, encrypted, private), the GitHub OIDC provider, the plan and apply roles, and a budget alert. Its own state moves into the bucket after the first apply. An AWS account can have only one GitHub OIDC provider, so check for an existing one first.

Roles are separate for each team (governance and each domain) and environment: eight apply roles and eight plan roles. Production apply roles can be assumed only from the matching GitHub environment, so nobody using these roles can skip the approval. Development roles can also be assumed by the maintainer's AWS user, to test a domain's access from a laptop; an admin login would hide permission problems. That user's ARN is an input, not committed, because the repo is public. The roles come from one list of teams, so adding a domain is one line.

## Versioned schemas and simpler topics

Agreed on 2026-12-31, not built yet. Where this differs from the sections above, this is the newer decision. Step 8 has the work.

The goal is a schema that a consumer can pin, and one place to see everything a domain owns.

### Schemas

```
schemas/
├── customers/customer/value-1.0.0.avsc
├── orders/order_placed/value-1.0.0.avsc
└── products/product/value-1.0.0.avsc
```

- **A published version never changes.** Each version is its own file. Topics and consumers pin a file, and move to another when they choose.
- **`schemas/` is shared, but each folder belongs to its domain.** Schemas are contracts that consumers need to find; `domains/` is deployment. Domains do not share types, because one change would then affect several of them.
- **Adding a file does nothing by itself.** It is registered when a topic pins it. Promoting a schema means changing production's pin.
- **String keys only.** The value schema's description says what the key is. An Avro key's bytes include its schema's ID, so any change to that schema can split one key into two. If a key schema is ever needed, it goes beside the value schema as `key-1.0.0.avsc` and stays the same for the life of the topic.
- **One record type per topic.**

Versions follow the same rules as the modules:

| Change                                         | Version | Namespace   | Topic                    |
| ---------------------------------------------- | ------- | ----------- | ------------------------ |
| wording only                                   | `1.0.1` | `orders.v1` | `orders.order_placed`    |
| compatible, such as a new field with a default | `1.1.0` | `orders.v1` | `orders.order_placed`    |
| breaking                                       | `2.0.0` | `orders.v2` | `orders.order_placed_v2` |

- **The namespace has only the major version.** When reading into generated classes, Confluent's Java deserializer looks by default for one with the writer's full name. With the whole version in the namespace, every release would break consumers pinned to an older one.
- **The full version is also in the schema,** as an extra `version` attribute that Avro ignores when reading data. It then shows in the registry and in generated code.
- **A breaking change gets a new topic,** which runs beside the old one until consumers have moved. The two namespaces let one application read both.

### Compatibility

A pinned consumer also needs to read data written with newer versions. Confluent's default, `BACKWARD`, does not promise that.

- The module gets an optional `compatibility` setting for each topic. Leaving it out keeps the registry's default, so the module forces nothing on its users.
- The setting limits the topic's owner, not its readers. The docs recommend `FULL_TRANSITIVE` for any topic that other teams read.
- The demo sets `FULL_TRANSITIVE` on all three topics.

### Topics

A `topics` module replaces `topic`. It takes a map, so one file lists everything a domain has in an environment:

```hcl
# domains/orders/development/terragrunt.hcl
inputs = {
  topics = {
    order_placed = {
      schema        = file("${get_repo_root()}/schemas/orders/order_placed/value-1.0.0.avsc")
      partitions    = 1
      compatibility = "FULL_TRANSITIVE"
      config        = { "retention.ms" = "604800000" }
    }
  }
}
```

- All of a domain's topics in an environment share one state and one module version.
- A folder for each topic still works, using the same module with one entry in the map. It suits a topic that needs its own state. The README mentions it, but the demo does not show it. All of a domain's folders in an environment should pin the same version, and a topic must be listed only once.
- Moving a live topic between the two layouts means moving its state. A mistake there can delete the topic.

### Supported module versions

The newest minor version and the one before it get patches. A third is supported only by choice. Older tags stay, because they cannot be deleted, but get no fixes.

### PR checks

- Count `schemas/<domain>/` as that domain's team in the one-team rule.
- Refuse a PR that edits, renames, or deletes a published schema.
- Check that a schema's file name, `version`, and namespace agree.
- Find topic units at either depth when checking that production is not newer than development.

### To confirm in development

- A domain's own keys can set the compatibility of its schemas.
- The registry refuses an incompatible schema, and whether that shows in the plan or only on apply.
- A consumer pinned to `1.0.0` reads a record written with `1.1.0`.

### Left out for now

- **A Maven artifact, or packages for other languages.** These only deliver the files, so they can come later without changing them. A package should hold every version, so that upgrading it changes nothing until a consumer picks another file.
- **A separate schemas repo.** With one live repo per team, schemas would need a shared repo or one per domain. A shared repo is easier for consumers, but each change then takes two PRs: one to publish and one to deploy.
- **Confluent's compatibility groups and migration rules.** They allow breaking changes within one topic, but are more complex than a new topic.

## Automation in the live repo

### On a PR

- Plan every affected unit, using a role that cannot write state or parameters. Plans run without a state lock, since locking writes to the bucket.
- Post one comment and update it on each push. List destroys and replacements first, then a collapsed full plan for each unit.
- Say at the top of the comment whether the environment is up or down. If it is down, governance plans show everything being created. Domain units are only validated, because the credentials they need do not exist.
- If the PR deletes a unit's folder and the environment is up, plan the destroy from the old commit.
- If the PR takes an environment down, plan the destroy of every unit in it.
- A PR that changes a status file should change nothing else, so its plan shows only the environment going up or down. This is a convention, not a check.
- Refuse a PR that deletes a domain's access while that domain still has units in the same environment. They need those credentials to be destroyed.
- Check that production's module version is not newer than development's. This allows a patch to an older version. It does not prove that either version was applied in development.
- Later, if wanted: check that planned topic names start with the domain's prefix, because Confluent refuses them only on apply. The `topic` module already adds the prefix, so this matters only to a team that skips the module.
- Find domains from the directory layout, not a hardcoded list, so a new domain gets plans and checks without workflow changes.
- Skip `examples/`, which is run by hand.
- PRs from forks get no credentials and no plan.

### On merge

- Apply development. Production has its own workflow, which runs only when a merge could change production, and waits for approval. It is separate so that a run waiting for approval does not hold up development. Terragrunt skips any environment whose status file says down (the `exclude` block in `root.hcl`), so merging a Dependabot PR never starts one.
- Destroy units whose folders were deleted. See "Removing things" below.
- Require the plan check, and require branches to be up to date before merging, so the plan a PR shows was made against the current `master`. It does not catch changes made outside git between the plan and the merge.
- Block direct pushes to the default branch, because they would have no reviewed plan. A solo maintainer cannot approve their own PR, so require passing checks rather than an approving review.
- Allow only one apply at a time per environment.

### Up and down

Each environment has a `governance/<environment>/status.hcl`:

```hcl
locals {
  up = false
}
```

- **Up:** merging a change to `true` creates the environment from what is on the default branch: governance first, then the domains. Domains are independent of each other, so their order does not matter.
- **Down:** merging a change to `false` destroys it in the reverse order, then confirms that no resources remain in state.
- Production needs the same approval as any other apply, in both directions.
- The file says what should exist, not what does. If a run fails partway, the two differ until a retry succeeds.
- The apply workflow can also be started by hand. It then applies every unit, to make the environment match the default branch. It has no up or down choice of its own.
- While the file says down, every run destroys whatever is left, so a failed down is finished by the next run.

The cost is two extra PRs for each demo, and a down PR that is forgotten leaves the environment running. The AWS budget alert does not see Confluent charges.

### Removing things

Deleting a unit's folder destroys what it created, using the code from before the deletion:

```shell
terragrunt run --all --filter '...[<old>...<new>]' --filter-allow-destroy -- apply
```

- Tested on 2026-12-28 with Terragrunt 1.2.4, using local state and placeholder resources: the deleted units were destroyed, dependents first, and the others were left alone. Confirmed with S3 state and Confluent on 2026-12-31, in #53 and #54.
- The leading `...` also selects units that depend on a changed one, so replacing the cluster updates every domain's access and parameters.
- Without `--filter-allow-destroy`, Terragrunt only warns, still succeeds, and leaves the resources running.
- `<old>` is the commit of the last successful apply run, which the workflow looks up in GitHub. Using the previous commit would lose a deletion when a run fails or is skipped.
- If the environment is down, there is nothing to destroy.
- Removing a domain takes two PRs, because each changes one team's configuration: the domain deletes its topics, then governance deletes its `-access` and `-handoff` units. After that, remove the domain from the bootstrap.
- Removing everything, including AWS, is covered in the [bootstrap README](bootstrap/README.md#removing-everything).

### Public output

The repos are public, so plan comments and workflow logs are too. Terraform masks sensitive values, but IDs and endpoints are visible. Saved plan files can contain secrets in plain text, so **never upload them as artifacts**.

## Dependabot

| Repo    | Watches                                 | Result                                                             |
| ------- | --------------------------------------- | ------------------------------------------------------------------ |
| modules | provider versions, GitHub Actions       | PR runs the module tests                                           |
| live    | module tags in `development`            | PR shows the development plan                                      |
| live    | module tags in `production`, separately | PR shows the production plan; blocked while newer than development |
| live    | GitHub Actions, bootstrap providers     | PR runs the usual checks                                           |

- It proposes the newest module version, so a patch to an older version is likely to need a manual bump. To confirm in step 6.
- Group its module bumps by team and environment, so one release does not open a PR per unit and no PR crosses the one-team rule. To confirm that grouping across directories works this way.
- In the modules repo it watches only `main` by default. Older versions get provider updates only if they are added to its configuration.
- Its PRs do not receive normal Actions secrets. This design stores none, but it does rely on OIDC working for those PRs.
- Terraform and Terragrunt versions are pinned in the repos and bumped by hand unless we find a supported way to automate it.

## Cost

Expected: a few cents a month on AWS, and close to nothing on Confluent while the clusters are idle. Data transfer is billed at $0.13 per GB; December 2026 came to about $0.02.

- Use Basic clusters and Stream Governance Essentials only. All domains share one cluster per environment; extra service accounts and keys cost nothing.
- Use 1 partition per topic in development and 2 in production: 9 in total. This Confluent organization predates April 16, 2024, so it is on the [older billing model](https://docs.confluent.io/cloud/current/billing/legacy-billing.html), where a Basic cluster's first 10 partitions are free. Newer organizations are billed by capacity (eCKU) instead, and may pay for any cluster that has a topic.
- Use standard SSM parameters with the default AWS key. Avoid Secrets Manager and customer-managed KMS keys, which have monthly fees.
- Use S3's own lock file rather than a DynamoDB table.
- Set a low AWS budget alert, around $2.
- Never create real infrastructure on a schedule.

## Demo shortcuts

Listed in the [README](README.md#do-not-copy-these-shortcuts), where people who might copy this will see them.

## Steps

### 1. Prepare

- [x] Run `gitty r` on `master` to close out the old layout as `1.2.0`, so it stays easy to find.
- [x] Rename this repo to `confluent-governance-demo`.
- [x] Create the modules repo, with a README, `VERSION` at `0.1.0-dev`, and no modules yet.
- [x] Install `terraform` and `terragrunt`, and pin their versions.

### 2. Test the assumptions

Done on 2026-12-21 in a throwaway Basic cluster in `us-west-2`, with Confluent provider 2.97.0. All three hold, so the design stands:

- [x] A schema subject role binding works beside a Basic cluster, and is enforced. Writing to `clickstream.*` succeeded, and writing to `finance.*` returned 403.
- [x] The Confluent provider manages topics and schemas with only the scoped keys and no Cloud API key.
- [x] The six ACLs (create, delete, describe, alter, describe configs, alter configs) are enough to create, change, and delete a topic. Creating `finance.user_event` returned 403.

Read grants, tested on 2026-12-22 the same way, with a `customers` and an `orders` domain. `orders` had a literal READ ACL on `customers.customer` and `DeveloperRead` on `customers.customer-value`. All twelve checks behaved as expected:

- [x] `orders` read the granted subject, and the schema by ID, which consumers need to deserialize.
- [x] `orders` consumed the message `customers` produced, using a consumer group named `orders.*`.
- [x] `orders` was refused when writing the granted subject (403), producing to the granted topic (`TOPIC_AUTHORIZATION_FAILED`), reading an ungranted topic or subject in the same domain (`TOPIC_AUTHORIZATION_FAILED`, 403), and using a consumer group named `customers.*` (`GROUP_AUTHORIZATION_FAILED`).

What the tests also showed:

- An out-of-scope schema is refused during the plan, but an out-of-scope topic plans cleanly and is refused only on apply. A PR would therefore look fine and fail after merging, so the plan workflow should check topic names against the domain's prefix.
- Bringing up governance takes several minutes, mostly waiting for role bindings and API keys to take effect. With two domains it took about six.

### 3. Build the modules

- [x] Add the PR checks and repository rules first, so every module arrives through a tested PR. The single required check is a `checks` job that gates the others. Both repos block force pushes and deletion of trunk and `x.y` branches, make tags immutable, and require PRs on the default branch; only the modules repo lets admins bypass, for `gitty r`.
- [x] Add Dependabot to the modules repo: weekly, one grouped PR for providers across all modules and one for actions, `main` only.
- [x] Add the four modules, one PR each, with tests and a short README.
- [x] Add the release check, and run it before pushing any tag, because pushed tags cannot be moved or deleted.
- [x] Release `0.1.0` with `gitty r`, using gitty 1.12.0 or later.

### 4. Build development

- [x] Write the bootstrap.
- [x] Protect the `development` and `production` GitHub environments, before the roles exist. GitHub creates a missing environment with no protection, which would let any branch use the apply roles.
- [x] Apply the bootstrap and store the Confluent Cloud API key in SSM.
- [x] Add the plan workflow, and `platform` with development's status file set to down. Domain plans, and the checks that need a domain or production, come with the first of each.
- [x] Add the apply workflow.
- [x] Make the plan check required on `master`, with branches up to date.
- [x] Bring development up and take it down again through PRs, before adding any domain. Done in #17 and #18: about four minutes up, two minutes down.
- [x] Add Dependabot to this repo, with one entry for each team.
- [ ] Confirm that a Dependabot PR can log in to AWS with OIDC. If not, its PRs need another way to get credentials.
- [x] Onboard each domain in its own governance PR, with `orders` granted only `customers.customer`.
- [x] Run each domain's plans and applies in its own job, with its own AWS role.
- [x] Add each domain's topic in its own PR: `customers.customer`, `products.product`, then `orders.order_placed`.
- [x] Delete a unit's folder in a PR while development is up, and confirm that its resources are destroyed. Done on 2026-12-31 in #53 and #54, which removed `products`; #55 and #56 added it back.
- [x] Remove the old `modules/`, `global.hcl`, environment directories, and `spike/`.

### 5. Prove the boundary

Done on 2026-12-29. `examples/check_boundary.py` repeats these checks, except the refusal before the grant, which was tested by hand before #30.

- [x] With the `orders` keys, try to create a topic and register a schema outside `orders.`. Both must be refused.
- [x] With the `orders` keys, consume `customers.customer` and read its schema. Both must work. Producing to it must be refused.
- [x] With the `orders` keys, try to read `products.product`. It must be refused. Then grant it in a governance PR and confirm the read works. This is the "request read access" walkthrough.
- [x] With the `orders` role, try to read another domain's SSM path and state, and governance's. All must be refused.

### 6. Build production and prove versioning

- [x] Make the workflows handle production, and refuse a module version newer than development's.
- [x] Add production with 2 partitions per topic, where development has 1, and confirm that its topics have 2.
- [x] Try the development keys against production. They must be refused. Done on 2026-12-29: 403 from Kafka when asked for production's cluster by ID, and 401 from the schema registry. Both clusters have the same bootstrap address, where development's keys reach development's cluster.
- [x] Release a small, visible change and upgrade development, while production's plan shows no changes. Done on 2026-12-29 with `0.3.0`, which changes a description, in #44. (`0.2.0` changed no Terraform code.) The upgrade PR was opened by hand, because Dependabot waits 3 days.
- [ ] Confirm that Dependabot opens separate PRs for development and production.
- [x] Before promoting, release `0.1.1` from `0.1/main`, apply it to production, and merge the fix forward to `main`. Done on 2026-12-31 in #50.
- [x] Promote production to `0.5.0`, the first version with both the `0.3.0` change and the fix. Promoting to `0.3.0` would have undone the fix. Done on 2026-12-31 in #51 (development) and #52 (production).

### 7. Share the workflows

Move the workflows to the modules repo, so others can use them without copying, and get fixes through Dependabot. Wait until production has been up and down once, because fixes are quicker while the workflows are here.

- [x] Move `plan`, `apply-environment`, and `apply-team` to the modules repo, with the role prefix and region as inputs. This repo keeps short files that say when to run them.
- [x] Release them with the modules, and pin them here by commit. They run with production's AWS access. Done on 2026-12-31 with `0.4.0`, in #47.
- [x] Confirm that they create and destroy real resources. Done on 2026-12-31: #49 created both environments, and #53 and #54 destroyed single units.
- [x] Keep the required check on `master` working. A small `plan` job here passes only if the shared workflow does, so its name does not change.
- [x] Document the limit: they expect governance and every domain in one repo. With one repo per team, only the part that applies one team's units carries over.

### 8. Version schemas and simplify topics

Do this while both environments are down, so no topics or state need to move.

- [ ] Modules: replace `topic` with `topics`, including the optional `compatibility` setting, and update the `add-topic` skill.
- [ ] Modules: update the shared workflows for `schemas/` and the new layout, and add the schema checks.
- [ ] Modules: document which versions are supported, then release `0.6.0`.
- [ ] Move this repo to `0.6.0`: governance and the shared workflows first, then one PR for each domain that adds its schema and replaces its topic folders.
- [ ] Bring development up and confirm the points listed above.
- [ ] Add a walkthrough: publish `orders.order_placed` `1.1.0`, adopt it in development, and show a consumer still pinned to `1.0.0`.

### 9. Document

- [x] Rewrite the README around the processes above, linking to the real PRs that show each one.
- [x] Add promoting, patching an older version, and removing a domain.
- [ ] Follow each walkthrough from a clean start to confirm it works as written.
- [x] Update `CLAUDE.md` as each step lands, and add one to the modules repo.
- [ ] Implement the items worth keeping from `proposed-claude-changes.md`, then delete that file and this one.
- [ ] Take both environments down, bring them up through PRs, and take them down again.
