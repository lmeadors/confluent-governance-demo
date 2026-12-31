# confluent-governance-demo

A working example of how a governance team and several domain teams can share Confluent Cloud safely, using Terraform, Terragrunt, and GitHub Actions.

- **Governance** creates the Kafka cluster, and gives each domain access to its own topics and schemas and nothing else.
- **Domain teams** create their own topics and schemas with the limited credentials governance hands them. They do not wait for governance to do it.
- **Every change is a pull request.** The plan is posted on the PR, and merging applies it. Production also waits for approval.

The process is the point, not the infrastructure. The environments are throwaway and normally down, so the evidence is in the pull requests below.

**Planning to copy this? Read [the shortcuts](#do-not-copy-these-shortcuts) first.**

## See it work

Each of these is a real PR, with its plan in the comments.

| Process                     | Where                                                                                                                                                                                                                                                                                                                                                 | What to look for                                                                                                  |
| --------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| Onboard a domain            | [#19](https://github.com/lmeadors/confluent-governance-demo/pull/19), [#22](https://github.com/lmeadors/confluent-governance-demo/pull/22), [#23](https://github.com/lmeadors/confluent-governance-demo/pull/23)                                                                                                                                      | two small files give a domain its account, access, and keys                                                       |
| Add a topic and its schema  | [#29](https://github.com/lmeadors/confluent-governance-demo/pull/29)                                                                                                                                                                                                                                                                                  | the `orders` team does this alone, with its own keys                                                              |
| Request read access         | [#30](https://github.com/lmeadors/confluent-governance-demo/pull/30)                                                                                                                                                                                                                                                                                  | governance grants `orders` one of `products`' topics, read-only                                                   |
| Hit the boundary            | [`check_boundary.py`](examples/check_boundary.py), added in [#35](https://github.com/lmeadors/confluent-governance-demo/pull/35)                                                                                                                                                                                                                      | 26 checks with real credentials: what `orders` can do, and what Confluent and AWS refuse                          |
| Release and adopt a version | [modules #13](https://github.com/lmeadors/confluent-governance-demo-modules/pull/13), [release `0.3.0`](https://github.com/lmeadors/confluent-governance-demo-modules/releases/tag/0.3.0), [#44](https://github.com/lmeadors/confluent-governance-demo/pull/44)                                                                                       | development gets the new version; production stays on the old one                                                 |
| Patch an older version      | [modules #17](https://github.com/lmeadors/confluent-governance-demo-modules/pull/17), [release `0.1.1`](https://github.com/lmeadors/confluent-governance-demo-modules/releases/tag/0.1.1), [#50](https://github.com/lmeadors/confluent-governance-demo/pull/50), [modules #18](https://github.com/lmeadors/confluent-governance-demo-modules/pull/18) | production gets only the fix, while development stays on a newer version; the fix then goes into the next release |
| Promote to production       | [#51](https://github.com/lmeadors/confluent-governance-demo/pull/51), [#52](https://github.com/lmeadors/confluent-governance-demo/pull/52)                                                                                                                                                                                                            | `0.5.0` runs in development first; production then waits for approval                                             |
| Remove a domain             | [#53](https://github.com/lmeadors/confluent-governance-demo/pull/53), [#54](https://github.com/lmeadors/confluent-governance-demo/pull/54)                                                                                                                                                                                                            | `products` deletes its topic, then governance deletes its access and `orders`' read grant on it                   |
| Bring an environment up     | [#17](https://github.com/lmeadors/confluent-governance-demo/pull/17), [#42](https://github.com/lmeadors/confluent-governance-demo/pull/42)                                                                                                                                                                                                            | a one-line change; production waited for approval                                                                 |
| Take it down                | [#45](https://github.com/lmeadors/confluent-governance-demo/pull/45)                                                                                                                                                                                                                                                                                  | both environments destroyed, topics first and the cluster last                                                    |

**Not shown yet:** an upgrade PR opened by Dependabot. [restructure-plan.md](restructure-plan.md) has the full design and what is left.

## How it fits together

| Where                                                                                              | What                                                            | Changed by                 |
| -------------------------------------------------------------------------------------------------- | --------------------------------------------------------------- | -------------------------- |
| [`bootstrap/`](bootstrap/README.md)                                                                | AWS state bucket, GitHub's login to AWS, roles, budget          | hand, once                 |
| `governance/`                                                                                      | each environment's cluster, and each domain's access            | PR                         |
| `domains/`                                                                                         | each domain's topics and schemas                                | PR                         |
| [confluent-governance-demo-modules](https://github.com/lmeadors/confluent-governance-demo-modules) | the Terraform modules and the workflows, pinned here by version | PR and release, over there |

There are three domains. `customers` and `products` each own one topic. `orders` owns one too, and reads theirs only where governance has granted it.

Topics are named `<domain>.<topic>`, such as `orders.order_placed`. The dot marks who owns the topic, and Confluent enforces it. The underscore only separates words for people.

What keeps the teams apart is their credentials, not the folders:

1. Governance creates a service account for each domain, which can use only names that start with its prefix.
2. It writes that account's keys to AWS SSM Parameter Store, under a path that only that domain's AWS roles can read.
3. The domain's Terraform runs in its own job, with its own AWS role and those keys. It never sees governance's keys, state, or Cloud API key.

**In this demo, that holds in Confluent and AWS, but not in GitHub.** All teams share this repo, so anyone who can push a branch to it could edit a workflow to act as another team, or to read governance's Cloud API key. With one repo per team, they could not.

GitHub logs in to AWS with short-lived credentials (OIDC), so it stores no keys. Terraform state is in S3.

## Making a change

1. Branch, change the configuration, and open a PR to `master`. Change one team per PR; the workflow refuses more.
2. The `plan` workflow comments on the PR with what would change. It must pass, on an up-to-date branch, before merging.
3. Merge. The `apply` workflow applies the change to development, if development is up. A change to production runs `apply production` instead, which waits for approval in GitHub.

Plan comments and logs are public, like the rest of the repo. PRs from forks get no credentials, so they get no plan, and GitHub does not block merging them. Move the change to a branch here first.

### Onboard a domain

1. Add its name to `domains` in `bootstrap/terraform.tfvars`, and apply the [bootstrap](bootstrap/README.md#adding-a-domain) by hand. This creates its AWS roles.
2. In a governance PR, copy another domain's `-access` and `-handoff` folders in `governance/<environment>/`. The domain's name comes from the folder's name.
3. Once that is applied, the domain can add topics.

### Add a topic

In a domain PR, copy another topic's folder in `domains/<domain>/<environment>/`, then change its name and schema.

**Renaming a topic, or lowering its partition count, deletes it and its data,** then creates it again. The plan says `must be replaced`. Nothing here stops you from merging that.

Or ask [Claude Code](https://code.claude.com). The modules repo has a skill that writes the files and opens the PR, but never applies or merges anything. Install it once, from this directory:

```shell
claude plugin marketplace add lmeadors/confluent-governance-demo-modules#0.2.0 --scope project
claude plugin install confluent-governance@confluent-governance --scope project
```

Then ask for what you need, such as "add a topic for orders: order_shipped events, keyed by order_id".

### Request read access

In a governance PR, add the topic's full name to `read_grants` in the reading domain's `-access` unit. It then gets read access to that topic and its value schema, and nothing else the other domain owns.

### Remove a domain

This takes two PRs for each environment, because each changes one team. **It permanently deletes the domain's topics and data there.**

1. In a domain PR, delete the domain's topic folders in `domains/<domain>/<environment>/`.
2. Once that is applied, delete its `-access` and `-handoff` folders in a governance PR, and remove its topics from other domains' `read_grants`. The workflow refuses this while the domain still has topics there.
3. When the domain is gone from every environment, remove its name from `domains` in `bootstrap/terraform.tfvars` and apply the bootstrap by hand.

### Bring an environment up or down

Each environment has a status file, such as `governance/development/status.hcl`:

```hcl
locals {
  up = false
}
```

Change it in a PR of its own. Merging `true` creates the environment, which takes about 10 minutes. **Merging `false` permanently deletes everything in it, including the data.** While it is down, other merges create nothing.

### Upgrade the modules

[Dependabot](.github/dependabot.yml) is set up to open a PR for each team and environment when a new version is released, after waiting 3 days in case the release is bad. It updates the shared workflows the same way. A PR that would give production a newer version than development is refused.

To upgrade by hand, change `ref` in each unit's `source`: development in one PR, then production in another. An older version can be patched, so production can get a fix without everything else that is new. Dependabot proposes the newest version, so expect to open the PR for a patch by hand.

**If you copy this repo, keep Dependabot on:** pinned versions never change by themselves. It does not update the skill, so change its version in `.claude/settings.json` too.

## Checking the boundary

[`examples/check_boundary.py`](examples/check_boundary.py) uses the `orders` team's real credentials to show what it can and cannot do. It reads the topics it was granted, then tries to write to them, create topics under other names, and read other teams' keys and state. Each of those must be refused. It is run by hand, not on every PR.

It needs development to be up, and an AWS login that may assume the development roles (`maintainer_arn` in the [bootstrap](bootstrap/README.md)). mise fetches [uv](https://docs.astral.sh/uv/), which installs the Python packages:

```shell
mise exec uv -- uv run examples/check_boundary.py
```

### Separate keys for each environment

Development's keys do not work in production, or the other way around. But both clusters can have the same bootstrap address, and then **the key decides which one you reach**. An application in production that is given development's keys gets no error: it connects, and uses development's data. Check the cluster ID, not the address, to tell which environment you are in.

## Fair questions

**Is this too much machinery for three topics?** Yes, for three topics. The topics are placeholders. The subject is how several teams change shared infrastructure without waiting for each other or breaking each other.

**Does governance become a bottleneck?** Only for access. A domain adds and changes its own topics and schemas without governance. It needs governance to be onboarded, and to read another domain's data.

**Why ACLs and not RBAC for topics?** The clusters are Basic, to keep the demo cheap, and Basic clusters do not support topic-level role bindings. Schemas do use RBAC. On a larger cluster type, role bindings would do both jobs.

**Why doesn't the domain that owns the data grant access to it?** Granting needs the cluster's admin key, which domains never get. The owner should approve the PR, though, and here it does not.

**Why Terragrunt?** Each unit needs its own state, credentials, and module version. Terragrunt generates the first two instead of repeating them in every folder.

**Is it ready for production?** No. The approach is meant to carry over, but this copy is a demo. Besides the shortcuts below, it does not cover private networking, monitoring, audit logs, disaster recovery, or rules for changing a schema safely.

## Do not copy these shortcuts

This is one person's demo in one repo. These parts are **not** how it should work in real life:

| This demo                                                                                         | Real life                                                                                    |
| ------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------- |
| Governance and all domains share one repo                                                         | One live repo per team, each with its own reviewers                                          |
| Anyone who can push a branch can use any team's plan role, and could read the Cloud API key       | Each repo can assume only its own team's roles                                               |
| PR plans use the Cloud API key, which has admin rights                                            | Plans use a read-only key                                                                    |
| Merging makes a new plan and applies it, so it can differ from the plan that was reviewed         | The reviewed plan is saved somewhere private, and exactly that is applied                    |
| The one-team rule does not cover shared files, such as `domains/root.hcl` and the workflows       | Those files have their own owners, who must approve changes                                  |
| One AWS account holds everything                                                                  | Separate accounts for production and non-production                                          |
| Production is a Basic, single-zone cluster                                                        | A cluster type with the uptime, networking, and access control production needs              |
| A one-line PR can delete production, and nothing protects topics from being replaced              | Clusters and topics have `prevent_destroy`, and deleting production takes more than one step |
| One person writes, approves, and applies every change                                             | Separate reviewers and approvers                                                             |
| Governance alone approves read grants                                                             | The domain that owns the data approves too                                                   |
| A domain's Terraform and its applications share one service account                               | Separate service accounts: one manages topics, others only produce or consume                |
| The maintainer's AWS admin login can apply anything from a laptop, skipping review and approval   | People have no standing production access; emergency access is temporary and logged          |
| Approving a production run applies the latest `master`, which may be newer than what was approved | Approval covers one exact commit                                                             |
| Keys are long-lived and not rotated                                                               | Keys are rotated on a schedule                                                               |
| Partition and retention limits live only in the module                                            | A policy check in the pipeline enforces them on every plan                                   |

## Cost

Expect a few cents a month on AWS. On Confluent, it depends on when your organization was created:

- **Before April 16, 2024:** probably on the [older billing model](https://docs.confluent.io/cloud/current/billing/legacy-billing.html), where an idle Basic cluster and its first 10 partitions are free. This demo uses 3 in development and 6 in production. Data transfer is still billed, at $0.13 per GB when this was written. That came to about $0.02 in December 2026.
- **Later:** billed by capacity, so any cluster with a topic may cost money while it is up.

The AWS budget alert does not see Confluent charges. Take an environment down when you are done with it.

## Working locally

[mise](https://mise.jdx.dev) installs the pinned Terraform and Terragrunt versions:

```shell
mise settings add idiomatic_version_file_enable_tools terraform
mise settings add idiomatic_version_file_enable_tools terragrunt
mise install
```

To plan without changing anything, log in to AWS, set `CONFLUENT_CLOUD_API_KEY` and `CONFLUENT_CLOUD_API_SECRET`, then:

```shell
cd governance/development/platform
terragrunt plan -lock=false
```

Leave applying to the workflow.

## Running your own copy

You need an AWS account, a Confluent Cloud account, and a Cloud API key that can manage the whole organization (`OrganizationAdmin`).

1. Follow the [bootstrap README](bootstrap/README.md). Protect the GitHub environments **before** applying it.
2. Set `bucket` in `governance/root.hcl` and `domains/root.hcl` to your state bucket.
3. Add a GitHub Actions variable named `AWS_ACCOUNT_ID`.
4. Require PRs and the `plan` check on `master`.
5. Check that `up` is `false` in both status files, then bring development up through a PR.

The bootstrap README also covers removing everything.
