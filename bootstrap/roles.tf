# One plan role and one apply role for each team in each environment.

data "aws_caller_identity" "current" {}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

locals {
  environments = ["development", "production"]
  ssm          = "arn:aws:ssm:${var.region}:${data.aws_caller_identity.current.account_id}"

  # What each team can reach in each environment. State paths match the unit's
  # directory in this repo.
  access = merge(
    {
      for env in local.environments : "governance-${env}" => {
        environment = env
        state       = "governance/${env}/"
        read        = ["${local.ssm}:parameter/governance/*", "${local.ssm}:parameter/domains/*/${env}/*"]
        write       = ["${local.ssm}:parameter/domains/*/${env}/*"]
      }
    },
    {
      for pair in setproduct(var.domains, local.environments) : "${pair[0]}-${pair[1]}" => {
        environment = pair[1]
        state       = "domains/${pair[0]}/${pair[1]}/"
        read        = ["${local.ssm}:parameter/domains/${pair[0]}/${pair[1]}/*"]
        write       = []
      }
    },
  )

  roles = merge(
    { for name, a in local.access : "${name}-plan" => merge(a, { apply = false }) },
    { for name, a in local.access : "${name}-apply" => merge(a, { apply = true }) },
  )
}

resource "aws_iam_role" "this" {
  for_each = local.roles

  name = "governance-demo-${each.key}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [{
        Effect    = "Allow"
        Principal = { Federated = aws_iam_openid_connect_provider.github.arn }
        Action    = "sts:AssumeRoleWithWebIdentity"
        Condition = {
          StringEquals = {
            "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
            # Apply roles need a job in the matching GitHub environment, which is
            # where production's approval is enforced.
            "token.actions.githubusercontent.com:sub" = (
              each.value.apply
              ? "${var.github_subject}:environment:${each.value.environment}"
              : "${var.github_subject}:pull_request"
            )
          }
        }
      }],
      # The maintainer can test a team's development access from a laptop.
      [for arn in [var.maintainer_arn] : {
        Effect    = "Allow"
        Principal = { AWS = arn }
        Action    = "sts:AssumeRole"
      } if each.value.environment == "development"],
    )
  })
}

resource "aws_iam_role_policy" "this" {
  for_each = local.roles

  name = "access"
  role = aws_iam_role.this[each.key].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Sid       = "ListOwnState"
          Effect    = "Allow"
          Action    = ["s3:ListBucket"]
          Resource  = [aws_s3_bucket.state.arn]
          Condition = { StringLike = { "s3:prefix" = "${each.value.state}*" } }
        },
        {
          Sid      = "ReadOwnState"
          Effect   = "Allow"
          Action   = ["s3:GetObject"]
          Resource = ["${aws_s3_bucket.state.arn}/${each.value.state}*"]
        },
        {
          Sid      = "ReadParameters"
          Effect   = "Allow"
          Action   = ["ssm:GetParameter", "ssm:GetParameters"]
          Resource = each.value.read
        },
      ],
      # Terraform reads metadata and tags for the parameters governance manages.
      # DescribeParameters lists names, never values.
      [for write in [each.value.write] : {
        Sid      = "DescribeParameters"
        Effect   = "Allow"
        Action   = ["ssm:DescribeParameters", "ssm:ListTagsForResource"]
        Resource = ["*"]
      } if length(write) > 0],
      [for state in [each.value.state] : {
        Sid      = "WriteOwnState"
        Effect   = "Allow"
        Action   = ["s3:PutObject"]
        Resource = ["${aws_s3_bucket.state.arn}/${state}*"]
      } if each.value.apply],
      [for state in [each.value.state] : {
        Sid      = "ReleaseOwnLock"
        Effect   = "Allow"
        Action   = ["s3:DeleteObject"]
        Resource = ["${aws_s3_bucket.state.arn}/${state}*.tflock"]
      } if each.value.apply],
      [for write in [each.value.write] : {
        Sid      = "WriteParameters"
        Effect   = "Allow"
        Action   = ["ssm:PutParameter", "ssm:DeleteParameter"]
        Resource = write
      } if each.value.apply && length(write) > 0],
    )
  })
}
