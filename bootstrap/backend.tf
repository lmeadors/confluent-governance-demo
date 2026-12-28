# Works only once the bucket exists. See the README before the first apply.
terraform {
  backend "s3" {
    bucket       = "lmeadors-confluent-governance-demo-state"
    key          = "bootstrap/terraform.tfstate"
    region       = "us-west-2"
    use_lockfile = true
  }
}
