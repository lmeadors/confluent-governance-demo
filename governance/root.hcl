# Shared by every governance unit. Domains have their own; never share this one.
#
# The confluent provider reads the Cloud API key from CONFLUENT_CLOUD_API_KEY and
# CONFLUENT_CLOUD_API_SECRET.

locals {
  environment = split("/", path_relative_to_include())[0]
  up          = read_terragrunt_config("${get_parent_terragrunt_dir()}/${local.environment}/status.hcl").locals.up
}

# While an environment is down, its units can be planned but not applied.
exclude {
  if      = !local.up
  actions = ["apply"]
}

# The path must stay under governance/<environment>/, because that is all the
# AWS roles in bootstrap/roles.tf allow.
remote_state {
  backend = "s3"
  generate = {
    path      = "backend.tf"
    if_exists = "overwrite"
  }
  config = {
    bucket       = "lmeadors-confluent-governance-demo-state"
    key          = "governance/${path_relative_to_include()}/terraform.tfstate"
    region       = "us-west-2"
    use_lockfile = true
  }
}

inputs = {
  environment = local.environment
  region      = "us-west-2"
}
