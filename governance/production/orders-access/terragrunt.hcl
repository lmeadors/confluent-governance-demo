include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "access" {
  path = find_in_parent_folders("access.hcl")
}

terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//domain-access?ref=0.1.1"
}

inputs = {
  # Other domains' topics that orders may read, with their value schemas.
  read_grants = ["customers.customer", "products.product"]
}
