# Shared by every governance unit. Domains have their own; never share this one.
#
# The confluent provider reads the Cloud API key from CONFLUENT_CLOUD_API_KEY and
# CONFLUENT_CLOUD_API_SECRET.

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
  environment = split("/", path_relative_to_include())[0]
  region      = "us-west-2"
}
