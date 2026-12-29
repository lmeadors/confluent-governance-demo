include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//topic?ref=0.1.0"
}

# Creates orders.order_placed.
inputs = {
  name             = "order_placed"
  schema           = file("schema.avsc")
  partitions_count = 2

  # Events, kept for 7 days.
  config = { "retention.ms" = "604800000" }
}
