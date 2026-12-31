include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//topics?ref=071a1371f4d4c90251445e0daa13854af9bdce93"
}

inputs = {
  topics = {
    # Events, kept for 7 days.
    order_placed = {
      schema        = file("${get_repo_root()}/schemas/orders/order_placed/value-1.0.0.avsc")
      partitions    = 1
      config        = { "retention.ms" = "604800000" }
      compatibility = "FULL_TRANSITIVE"
    }
  }
}
