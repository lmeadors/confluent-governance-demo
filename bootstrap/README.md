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

`terraform.tfvars` holds the values specific to this copy. In your own copy, rename `backend.tf` to `backend.tf.example` until the bucket exists, change `state_bucket` in both files, and set `github_subject` to what this prints:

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

To remove one, first remove its topics and its access through PRs, in every environment. Those runs need its roles. Then take its name out of `domains` and apply.

## Removing everything

This permanently deletes all Terraform state, including old versions. Anything still running in Confluent would then have to be found and deleted by hand.

1. Take both environments down, and check in the Confluent Cloud console that they are gone.
2. Move the bootstrap's own state back to your machine, because it is in the bucket you are about to delete:

   ```shell
   mv backend.tf backend.tf.example
   terraform init -migrate-state
   terraform state list   # must still show the resources
   ```

3. In `main.tf`, delete the `lifecycle` block from `aws_s3_bucket.state` and add `force_destroy = true`, which lets Terraform delete a bucket that is not empty. Then apply, because the setting works only once it is in the state:

   ```shell
   terraform apply
   ```

4. If you imported the GitHub OIDC provider, or anything else in the account now uses it, remove it from the state so that it is not deleted:

   ```shell
   terraform state rm aws_iam_openid_connect_provider.github
   ```

5. Read the plan, then confirm:

   ```shell
   terraform destroy
   ```

6. Delete what was created by hand:

   ```shell
   aws ssm delete-parameters --region us-west-2 \
     --names /governance/confluent_cloud_api_key /governance/confluent_cloud_api_secret

   for env in development production; do
     gh api -X DELETE "repos/lmeadors/confluent-governance-demo/environments/$env"
   done
   ```

7. Delete the Cloud API key in the Confluent Cloud console, and the local `terraform.tfstate` files.

Undo the `main.tf` edit rather than committing it.

## Tests

```shell
terraform init -backend=false
terraform test
```

The tests mock AWS, so they need no credentials and create nothing. They check who can assume each role and what it can reach, but not that AWS accepts the configuration.
