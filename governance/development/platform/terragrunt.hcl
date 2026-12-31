include "root" {
  path = find_in_parent_folders("root.hcl")
}

terraform {
  source = "git::https://github.com/lmeadors/confluent-governance-demo-modules.git//platform?ref=0.5.0"
}
