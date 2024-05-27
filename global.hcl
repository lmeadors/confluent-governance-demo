locals {
  aws_region = "us-east-2"
}

inputs = {
  aws_region = local.aws_region
  user_event_topic_config = {
    partitions_count = 1
  }
}

generate "provider_versions" {
  path      = "provider_versions.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
  terraform {
    required_providers {
      confluent = {
        source  = "confluentinc/confluent"
        version = "1.76.0"
      }
      aws = {
        source  = "hashicorp/aws"
        version = "5.51.1 "
      }
    }
  }
  EOF
}

# Generate an AWS provider block
generate "aws_provider" {
#  name      = "aws"
  path      = "aws_provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
  provider "aws" {
    region = "${local.aws_region}"
  }
  EOF
}

generate "confluent_provider" {
#  name      = "confluent"
  path      = "confluent_provider.tf"
  if_exists = "overwrite_terragrunt"
  contents  = <<EOF
  provider "confluent" {
    cloud_api_key    = var.confluent_cloud_api_key
    cloud_api_secret = var.confluent_cloud_api_secret
  }
  EOF
}

remote_state {
  backend = "local"
  config = {
    path = "${get_parent_terragrunt_dir()}/${path_relative_to_include()}/terraform.tfstate"
  }
  generate = {
    path = "backend.tf"
    if_exists = "overwrite"
  }
}
