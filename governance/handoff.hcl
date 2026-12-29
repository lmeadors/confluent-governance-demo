# Shared by every <domain>-handoff unit: writes one domain's keys and endpoints to SSM.

locals {
  domain = trimsuffix(basename(get_terragrunt_dir()), "-handoff")
}

# Must match the region in bootstrap, whose roles allow these parameters only there.
generate "aws_provider" {
  path      = "aws_provider.tf"
  if_exists = "overwrite"
  contents  = <<-EOF
    provider "aws" {
      region = "us-west-2"
    }
  EOF
}

dependency "platform" {
  config_path = "../platform"

  # Stand-ins while platform does not exist. Never allow apply here.
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "destroy"]
  mock_outputs = {
    kafka_cluster = {
      id                 = "lkc-mock"
      rest_endpoint      = "https://mock.invalid:443"
      bootstrap_endpoint = "SASL_SSL://mock.invalid:9092"
    }
    schema_registry = {
      id            = "lsrc-mock"
      rest_endpoint = "https://mock.invalid"
    }
  }
}

dependency "access" {
  config_path = "../${local.domain}-access"

  mock_outputs_allowed_terraform_commands = ["validate", "plan", "destroy"]
  mock_outputs = {
    kafka_api_key           = { id = "mock", secret = "mock" }
    schema_registry_api_key = { id = "mock", secret = "mock" }
  }
}

# Never pass platform's admin key here.
inputs = {
  domain                  = local.domain
  kafka_cluster           = dependency.platform.outputs.kafka_cluster
  schema_registry         = dependency.platform.outputs.schema_registry
  kafka_api_key           = dependency.access.outputs.kafka_api_key
  schema_registry_api_key = dependency.access.outputs.schema_registry_api_key
}
