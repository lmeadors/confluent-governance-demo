# Mocked: needs no credentials and creates nothing.
mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "111122223333" }
  }
  mock_resource "aws_s3_bucket" {
    defaults = { arn = "arn:aws:s3:::state" }
  }
  mock_resource "aws_iam_openid_connect_provider" {
    defaults = { arn = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com" }
  }
}

variables {
  region         = "us-west-2"
  state_bucket   = "state"
  github_subject = "repo:me@1/demo@2"
  domains        = ["customers", "orders"]
  maintainer_arn = "arn:aws:iam::111122223333:user/me"
  alert_email    = "me@example.com"
}

run "creates_a_role_for_each_team_environment_and_purpose" {
  assert {
    condition     = length(aws_iam_role.this) == 12
    error_message = "Three teams, two environments, and two purposes need 12 roles."
  }
}

run "trusts_only_the_right_callers" {
  assert {
    condition = alltrue([
      for name, role in aws_iam_role.this :
      jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == (
        endswith(name, "-production-apply") ? "repo:me@1/demo@2:environment:production" :
        endswith(name, "-development-apply") ? "repo:me@1/demo@2:environment:development" :
        "repo:me@1/demo@2:pull_request"
      )
    ])
    error_message = "Apply roles must need the matching GitHub environment, and plan roles a pull request."
  }
  assert {
    condition = alltrue([
      for name, role in aws_iam_role.this :
      jsondecode(role.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    ])
    error_message = "Every role must check the token's audience."
  }
  assert {
    condition = alltrue([
      for name, role in aws_iam_role.this :
      length(jsondecode(role.assume_role_policy).Statement) == (strcontains(name, "-production-") ? 1 : 2)
    ])
    error_message = "The maintainer may assume development roles only."
  }
}

run "keeps_a_domain_in_its_own_paths" {
  assert {
    condition = alltrue(flatten([
      for name, policy in aws_iam_role_policy.this : [
        for s in jsondecode(policy.policy).Statement : [
          for r in s.Resource :
          r == "arn:aws:s3:::state" ||
          startswith(r, "arn:aws:s3:::state/domains/orders/development/") ||
          r == "arn:aws:ssm:us-west-2:111122223333:parameter/domains/orders/development/*"
        ]
      ] if startswith(name, "orders-development-")
    ]))
    error_message = "A domain must reach only its own state and parameters, in one environment."
  }
  assert {
    condition = alltrue(flatten([
      for name, policy in aws_iam_role_policy.this : [
        for s in jsondecode(policy.policy).Statement :
        s.Condition.StringLike["s3:prefix"] == "domains/orders/development/*" if s.Sid == "ListOwnState"
      ] if startswith(name, "orders-development-")
    ]))
    error_message = "A domain must be able to list only its own state."
  }
}

run "lets_only_apply_roles_write" {
  assert {
    condition = alltrue(flatten([
      for name, policy in aws_iam_role_policy.this : [
        for s in jsondecode(policy.policy).Statement : [
          for a in s.Action : can(regex(":(Get|List|Describe)", a))
        ]
      ] if endswith(name, "-plan")
    ]))
    error_message = "Plan roles must be read-only."
  }
  assert {
    condition = alltrue(flatten([
      for name, policy in aws_iam_role_policy.this : [
        for s in jsondecode(policy.policy).Statement : startswith(name, "governance-") if s.Sid == "WriteParameters"
      ]
    ]))
    error_message = "Only governance may write parameters."
  }
  assert {
    condition = alltrue(flatten([
      for name, policy in aws_iam_role_policy.this : [
        for s in jsondecode(policy.policy).Statement :
        s.Resource == ["arn:aws:ssm:us-west-2:111122223333:parameter/domains/*/${split("-", name)[1]}/*"] if s.Sid == "WriteParameters"
      ]
    ]))
    error_message = "Governance must write only domain parameters, in one environment."
  }
}

run "rejects_a_wildcard_repo" {
  command = plan
  variables {
    github_subject = "repo:me@1/*"
  }
  expect_failures = [var.github_subject]
}

run "rejects_a_whole_account_as_maintainer" {
  command = plan
  variables {
    maintainer_arn = "arn:aws:iam::111122223333:root"
  }
  expect_failures = [var.maintainer_arn]
}
