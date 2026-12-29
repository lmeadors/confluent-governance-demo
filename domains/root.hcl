# Shared by every domain unit, at domains/<domain>/<environment>/<topic>/. The
# domain comes from the path, so each unit reads only its own domain's keys.
#
# Never use a Terragrunt dependency on governance or another domain here: it
# would read their state, which holds keys.

locals {
  path        = split("/", path_relative_to_include())
  domain      = local.path[0]
  environment = local.path[1]
  up          = read_terragrunt_config("${get_parent_terragrunt_dir()}/../governance/${local.environment}/status.hcl").locals.up
}

# While an environment is down, the keys below do not exist.
exclude {
  if      = !local.up
  actions = ["apply"]
}

# The path must stay under domains/<domain>/<environment>/, because that is all
# the AWS roles in bootstrap/roles.tf allow.
remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite"
  }
  config = {
    bucket       = "lmeadors-confluent-governance-demo-state"
    key          = "domains/${path_relative_to_include()}/terraform.tfstate"
    region       = "us-west-2"
    use_lockfile = true
  }
}

# Governance writes these parameters. The keys work only on names that start
# with "<domain>.", and on topics the domain was granted.
generate "providers" {
  path      = "providers.tf"
  if_exists = "overwrite"
  contents  = <<-EOF
    provider "aws" {
      region = "us-west-2"
    }

    data "aws_ssm_parameter" "handoff" {
      for_each = toset([
        "kafka_id", "kafka_rest_endpoint", "kafka_api_key", "kafka_api_secret",
        "schema_registry_id", "schema_registry_rest_endpoint",
        "schema_registry_api_key", "schema_registry_api_secret",
      ])
      name = "/domains/${local.domain}/${local.environment}/$${each.key}"
    }

    provider "confluent" {
      kafka_id                      = data.aws_ssm_parameter.handoff["kafka_id"].value
      kafka_rest_endpoint           = data.aws_ssm_parameter.handoff["kafka_rest_endpoint"].value
      kafka_api_key                 = data.aws_ssm_parameter.handoff["kafka_api_key"].value
      kafka_api_secret              = data.aws_ssm_parameter.handoff["kafka_api_secret"].value
      schema_registry_id            = data.aws_ssm_parameter.handoff["schema_registry_id"].value
      schema_registry_rest_endpoint = data.aws_ssm_parameter.handoff["schema_registry_rest_endpoint"].value
      schema_registry_api_key       = data.aws_ssm_parameter.handoff["schema_registry_api_key"].value
      schema_registry_api_secret    = data.aws_ssm_parameter.handoff["schema_registry_api_secret"].value
    }
  EOF
}

inputs = {
  domain = local.domain
}
