include "root" {
  path = find_in_parent_folders("root.hcl")
}

include "handoff" {
  path = find_in_parent_folders("handoff.hcl")
}

terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//credential-handoff?ref=0.6.0"
}
