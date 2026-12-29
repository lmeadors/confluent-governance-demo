# Shared by every <domain>-access unit: creates one domain's account, ACLs, and keys.

locals {
  domain = trimsuffix(basename(get_terragrunt_dir()), "-access")
}

dependency "platform" {
  config_path = "../platform"

  # Stand-ins while platform does not exist. Never allow apply here.
  mock_outputs_allowed_terraform_commands = ["validate", "plan", "destroy"]
  mock_outputs = {
    environment_id = "env-mock"
    kafka_cluster = {
      id            = "lkc-mock"
      api_version   = "cmk/v2"
      kind          = "Cluster"
      rest_endpoint = "https://mock.invalid:443"
    }
    schema_registry = {
      id            = "lsrc-mock"
      api_version   = "srcm/v3"
      kind          = "Cluster"
      resource_name = "crn://confluent.cloud/organization=mock/environment=env-mock/schema-registry=lsrc-mock"
    }
    admin_kafka_api_key = { id = "mock", secret = "mock" }
  }
}

inputs = {
  domain              = local.domain
  environment_id      = dependency.platform.outputs.environment_id
  kafka_cluster       = dependency.platform.outputs.kafka_cluster
  schema_registry     = dependency.platform.outputs.schema_registry
  admin_kafka_api_key = dependency.platform.outputs.admin_kafka_api_key
}
