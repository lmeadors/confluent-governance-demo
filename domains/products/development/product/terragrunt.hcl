include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//topic?ref=0.1.0"
}

# Creates products.product.
inputs = {
  name             = "product"
  schema           = file("schema.avsc")
  partitions_count = 1

  # Keeps the latest record for each key, the product's id.
  config = { "cleanup.policy" = "compact" }
}
