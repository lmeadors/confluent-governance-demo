# confluent-governance-demo

A demonstration of how a governance team and several domain teams can share Confluent Cloud safely, using Terraform, Terragrunt, and GitHub Actions.

- **Governance** creates the Kafka cluster, and gives each domain access to its own topics and schemas and nothing else.
- **Domain teams** create their own topics and schemas with the limited credentials governance hands them.
- **Every change is a pull request.** The plan is posted on the PR, and merging applies it.

The process is the point, not the infrastructure. The environments are throwaway and normally down.

> **Still being built.** Development works: it has been brought up and taken down through PRs ([#17](https://github.com/lmeadors/confluent-governance-demo/pull/17), [#18](https://github.com/lmeadors/confluent-governance-demo/pull/18)), and all three domains have added their topics. Production works too, and was first brought up in [#42](https://github.com/lmeadors/confluent-governance-demo/pull/42). [restructure-plan.md](restructure-plan.md) has the full design and what is done.

## Do not copy these shortcuts

This is one person's demo in one repo. These parts are **not** how it should work in real life:

| This demo                                                                                         | Real life                                                                           |
| ------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------- |
| Governance and all domains share one repo                                                         | One live repo per team, each with its own reviewers                                 |
| Anyone who can push a branch can run plans for any team                                           | Each repo can assume only its own team's roles                                      |
| PR plans use the Cloud API key, which has admin rights                                            | Plans use a read-only key                                                           |
| One AWS account holds everything                                                                  | Separate accounts for production and non-production                                 |
| One person writes, approves, and applies every change                                             | Separate reviewers and approvers                                                    |
| Governance alone approves read grants                                                             | The domain that owns the data approves too                                          |
| A domain's Terraform and its applications share one service account                               | Separate service accounts: one manages topics, others only produce or consume       |
| The maintainer's AWS admin login can apply anything from a laptop, skipping review and approval   | People have no standing production access; emergency access is temporary and logged |
| Approving a production run applies the latest `master`, which may be newer than what was approved | Approval covers one exact commit                                                    |
| Keys are long-lived and not rotated                                                               | Keys are rotated on a schedule                                                      |
| Partition and retention limits live only in the module                                            | A policy check in the pipeline enforces them on every plan                          |

## How it fits together

| Where                                                                                              | What                                                   | Changed by                 |
| -------------------------------------------------------------------------------------------------- | ------------------------------------------------------ | -------------------------- |
| [`bootstrap/`](bootstrap/README.md)                                                                | AWS state bucket, GitHub's login to AWS, roles, budget | hand, once                 |
| `governance/`                                                                                      | each environment's cluster, and each domain's access   | PR                         |
| `domains/`                                                                                         | each domain's topics and schemas                       | PR                         |
| [confluent-governance-demo-modules](https://github.com/lmeadors/confluent-governance-demo-modules) | the Terraform modules, pinned here by version          | PR and release, over there |

There are three domains. `customers` and `products` each own one topic. `orders` owns one too, and reads theirs only where governance has granted it.

Topics are named `<domain>.<topic>`, such as `orders.order_placed`. The dot marks who owns the topic, and Confluent enforces it. The underscore only separates words for people.

Terraform state is in S3. GitHub logs in to AWS with short-lived credentials (OIDC), so it stores no keys. The Confluent Cloud API key is in AWS SSM Parameter Store.

## Making a change

1. Branch, change the configuration, and open a PR to `master`.
2. The `plan` workflow comments on the PR with what would change. It must pass, on an up-to-date branch, before merging.
3. Merge. The `apply` workflow applies the change to development, if development is up. A change to production runs `apply production` instead, which waits for approval in GitHub.

Plan comments and logs are public, like the rest of the repo. PRs from forks get no credentials, so they get no plan.

### Adding a topic with Claude Code

The modules repo has a [Claude Code](https://code.claude.com) skill that writes the files and opens the PR for you. Install it once, from this directory:

```shell
claude plugin marketplace add lmeadors/confluent-governance-demo-modules#0.2.0 --scope project
claude plugin install confluent-governance@confluent-governance --scope project
```

Then ask for what you need, such as "add a topic for orders: order_shipped events, keyed by order_id". It never applies or merges anything.

## Separate keys for each environment

Development's keys do not work in production, or the other way around. But both clusters can have the same bootstrap address, and then **the key decides which one you reach**. An application in production that is given development's keys gets no error: it connects, and uses development's data. Check the cluster ID, not the address, to tell which environment you are in.

## Checking the boundary

[`examples/check_boundary.py`](examples/check_boundary.py) uses the `orders` team's real credentials to show what it can and cannot do. It reads the topics it was granted, then tries to write to them, create topics under other names, and read other teams' keys and state. Each of those must be refused.

It needs development to be up, and an AWS login that may assume the development roles (`maintainer_arn` in the [bootstrap](bootstrap/README.md)). mise fetches [uv](https://docs.astral.sh/uv/), which installs the Python packages:

```shell
mise exec uv -- uv run examples/check_boundary.py
```

## Staying up to date

[Dependabot](.github/dependabot.yml) opens a PR when a new version of the modules is released, with one PR for each team. Each gets a plan like any other change, so you see what an upgrade does before merging it. **If you copy this repo, keep it on:** pinned versions never change by themselves. It does not update the skill, so change its version in `.claude/settings.json` when you upgrade the modules.

## Bringing an environment up or down

Each environment has a status file, such as `governance/development/status.hcl`:

```hcl
locals {
  up = false
}
```

Change it in a PR of its own. Merging `true` creates the environment, which takes a few minutes. **Merging `false` permanently deletes everything in it.** While it is down, other merges create nothing.

An idle Basic cluster should cost nothing, but topics and traffic can, depending on when your Confluent organization was created: see [Cost](restructure-plan.md#cost). The AWS budget alert does not see Confluent charges, so take an environment down when you are done with it.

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

The bootstrap README also covers removing everything.
