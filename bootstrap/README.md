# Bootstrap

The AWS resources that everything else depends on. Applied once, by hand, with an AWS admin login. It stays up when the environments are down, and should cost a few cents a month at most.

- an S3 bucket for Terraform state: versioned, encrypted, and private
- GitHub's login to AWS (OIDC), so no AWS keys are stored in GitHub
- one plan role and one apply role for each team in each environment
- an email alert when the account's monthly spend passes $2

## What the roles allow

| Role  | Who can use it                                        | State           | SSM parameters                                               |
|-------|-------------------------------------------------------|-----------------|--------------------------------------------------------------|
| plan  | pull request jobs in this repo                        | read its own    | read its own                                                 |
| apply | jobs in the GitHub environment with the matching name | read, write own | read its own; governance also writes the domains' parameters |

"Its own" means one team in one environment, such as `domains/orders/development/`. Governance can also read `/governance/`, where the Confluent Cloud API key is kept, and every domain's parameters. No role can reach the bootstrap's own state.

The maintainer can also assume any development role from a laptop, to test what a team can really do.

**Not how it should work in real life:** any pull request from a branch in this repo can use every plan role, including governance's, which can read the Cloud API key. See the demo shortcuts in [restructure-plan.md](../restructure-plan.md).

## Setting it up

### 1. Protect the GitHub environments first

Do this **before** applying. If a workflow names an environment that does not exist, GitHub creates it with no protection, and any branch could then use the apply roles.

```shell
repo=lmeadors/confluent-governance-demo
me=$(gh api user --jq .id)

gh api -X PUT "repos/$repo/environments/development" --input - <<JSON
{"deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON

gh api -X PUT "repos/$repo/environments/production" --input - <<JSON
{"reviewers": [{"type": "User", "id": $me}],
 "deployment_branch_policy": {"protected_branches": false, "custom_branch_policies": true}}
JSON

for env in development production; do
  gh api -X POST "repos/$repo/environments/$env/deployment-branch-policies" -f name=master
done
```

Only `master` can then use the apply roles, and production waits for approval.

### 2. Check the values

`terraform.tfvars` holds the values specific to this copy. In your own copy, change `state_bucket` there and in `backend.tf.example`, and set `github_subject` to what this prints:

```shell
gh api repos/lmeadors/confluent-governance-demo/actions/oidc/customization/sub --jq .sub_claim_prefix
```

Two values are private. Put them in `.envrc`, which is not committed:

```shell
export TF_VAR_maintainer_arn=...   # your IAM user or role; root does not work
export TF_VAR_alert_email=...
```

An AWS account can have only one GitHub OIDC provider. Check for one:

```shell
aws iam list-open-id-connect-providers
```

If `token.actions.githubusercontent.com` is listed, something else in the account may depend on it. Import it instead of creating it, and do not destroy it later:

```shell
terraform import aws_iam_openid_connect_provider.github <arn>
```

### 3. Apply, then move the state into the bucket

```shell
terraform init
terraform apply
mv backend.tf.example backend.tf
terraform init -migrate-state
```

Commit the rename. Once `terraform state list` shows the resources, delete the local `terraform.tfstate` files.

### 4. Store the Confluent Cloud API key

With the key and secret in the environment:

```shell
aws ssm put-parameter --region us-west-2 --type SecureString \
  --name /governance/confluent_cloud_api_key --value "$CONFLUENT_CLOUD_API_KEY"
aws ssm put-parameter --region us-west-2 --type SecureString \
  --name /governance/confluent_cloud_api_secret --value "$CONFLUENT_CLOUD_API_SECRET"
```

## Adding a domain

Add its name to `domains` in `terraform.tfvars` and apply.

## Tests

```shell
terraform init -backend=false
terraform test
```

The tests mock AWS, so they need no credentials and create nothing. They check who can assume each role and what it can reach, but not that AWS accepts the configuration.
