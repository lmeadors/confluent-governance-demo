# Throwaway test. Must run WITHOUT a Cloud API key in the environment.
# Reading governance state directly is a shortcut for this test only.
terraform {
  required_providers {
    confluent = {
      source  = "confluentinc/confluent"
      version = "~> 2.0"
    }
  }
}

data "terraform_remote_state" "governance" {
  backend = "local"
  config = {
    path = "../governance/terraform.tfstate"
  }
}

locals {
  access = data.terraform_remote_state.governance.outputs.domain
  schema = jsonencode({
    type   = "record"
    name   = "Spike"
    fields = [{ name = "id", type = "string" }]
  })
}

# Assumption 2: do scoped keys alone work?
provider "confluent" {
  kafka_id                      = local.access.kafka_id
  kafka_rest_endpoint           = local.access.kafka_endpoint
  kafka_api_key                 = local.access.kafka_key
  kafka_api_secret              = local.access.kafka_secret
  schema_registry_id            = local.access.registry_id
  schema_registry_rest_endpoint = local.access.registry_url
  schema_registry_api_key       = local.access.registry_key
  schema_registry_api_secret    = local.access.registry_secret
}

variable "partitions" {
  type    = number
  default = 1
}

variable "retention_ms" {
  type    = string
  default = "86400000"
}

variable "out_of_scope" {
  type        = bool
  default     = false
  description = "Also try to create a topic and schema outside the prefix. Both must be refused."
}

# Assumption 3: are the ACLs enough to create, change, and delete?
resource "confluent_kafka_topic" "allowed" {
  topic_name       = "clickstream.user_event"
  partitions_count = var.partitions
  config = {
    "retention.ms" = var.retention_ms
  }
}

resource "confluent_schema" "allowed" {
  subject_name = "clickstream.user_event-value"
  format       = "AVRO"
  schema       = local.schema
}

resource "confluent_kafka_topic" "refused" {
  count            = var.out_of_scope ? 1 : 0
  topic_name       = "finance.user_event"
  partitions_count = 1
}

resource "confluent_schema" "refused" {
  count        = var.out_of_scope ? 1 : 0
  subject_name = "finance.user_event-value"
  format       = "AVRO"
  schema       = local.schema

  # Reach the real write, instead of being refused by the plan-time check.
  skip_validation_during_plan = true
}
