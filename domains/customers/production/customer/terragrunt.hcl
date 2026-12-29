include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//topic?ref=0.1.0"
}

# Creates customers.customer.
inputs = {
  name             = "customer"
  schema           = file("schema.avsc")
  partitions_count = 2

  # Keeps the latest record for each key, the customer's id.
  config = { "cleanup.policy" = "compact" }
}
