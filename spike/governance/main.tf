# Throwaway test. Uses the Cloud API key from CONFLUENT_CLOUD_API_KEY and
# CONFLUENT_CLOUD_API_SECRET.
terraform {
  required_providers {
    confluent = {
      source  = "confluentinc/confluent"
      version = "~> 2.0"
    }
  }
}

provider "confluent" {}

locals {
  prefix = "clickstream."
}

resource "confluent_environment" "this" {
  display_name = "spike"
  stream_governance {
    package = "ESSENTIALS"
  }
}

resource "confluent_kafka_cluster" "this" {
  display_name = "spike"
  availability = "SINGLE_ZONE"
  cloud        = "AWS"
  region       = "us-west-2"
  basic {}
  environment {
    id = confluent_environment.this.id
  }
}

data "confluent_schema_registry_cluster" "this" {
  environment {
    id = confluent_environment.this.id
  }
  depends_on = [confluent_kafka_cluster.this]
}

# Cluster admin: only used to create ACLs, never given to the domain.
resource "confluent_service_account" "admin" {
  display_name = "spike-admin"
}

resource "confluent_role_binding" "admin" {
  principal   = "User:${confluent_service_account.admin.id}"
  role_name   = "CloudClusterAdmin"
  crn_pattern = confluent_kafka_cluster.this.rbac_crn
}

resource "confluent_api_key" "admin" {
  display_name = "spike-admin"
  owner {
    id          = confluent_service_account.admin.id
    api_version = confluent_service_account.admin.api_version
    kind        = confluent_service_account.admin.kind
  }
  managed_resource {
    id          = confluent_kafka_cluster.this.id
    api_version = confluent_kafka_cluster.this.api_version
    kind        = confluent_kafka_cluster.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [confluent_role_binding.admin]
}

# The domain team.
resource "confluent_service_account" "domain" {
  display_name = "spike-clickstream"
}

resource "confluent_kafka_acl" "domain" {
  for_each = toset(["CREATE", "DELETE", "DESCRIBE", "ALTER", "DESCRIBE_CONFIGS", "ALTER_CONFIGS"])

  kafka_cluster {
    id = confluent_kafka_cluster.this.id
  }
  resource_type = "TOPIC"
  resource_name = local.prefix
  pattern_type  = "PREFIXED"
  principal     = "User:${confluent_service_account.domain.id}"
  host          = "*"
  operation     = each.value
  permission    = "ALLOW"
  rest_endpoint = confluent_kafka_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.admin.id
    secret = confluent_api_key.admin.secret
  }
}

# Assumption 1: does this work beside a Basic cluster?
resource "confluent_role_binding" "domain_subjects" {
  principal   = "User:${confluent_service_account.domain.id}"
  role_name   = "ResourceOwner"
  crn_pattern = "${data.confluent_schema_registry_cluster.this.resource_name}/subject=${local.prefix}*"
}

resource "confluent_api_key" "domain_kafka" {
  display_name = "spike-clickstream-kafka"
  owner {
    id          = confluent_service_account.domain.id
    api_version = confluent_service_account.domain.api_version
    kind        = confluent_service_account.domain.kind
  }
  managed_resource {
    id          = confluent_kafka_cluster.this.id
    api_version = confluent_kafka_cluster.this.api_version
    kind        = confluent_kafka_cluster.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [confluent_kafka_acl.domain]
}

resource "confluent_api_key" "domain_schema_registry" {
  display_name = "spike-clickstream-sr"
  owner {
    id          = confluent_service_account.domain.id
    api_version = confluent_service_account.domain.api_version
    kind        = confluent_service_account.domain.kind
  }
  managed_resource {
    id          = data.confluent_schema_registry_cluster.this.id
    api_version = data.confluent_schema_registry_cluster.this.api_version
    kind        = data.confluent_schema_registry_cluster.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [confluent_role_binding.domain_subjects]
}

output "domain" {
  sensitive = true
  value = {
    kafka_id        = confluent_kafka_cluster.this.id
    kafka_endpoint  = confluent_kafka_cluster.this.rest_endpoint
    kafka_key       = confluent_api_key.domain_kafka.id
    kafka_secret    = confluent_api_key.domain_kafka.secret
    registry_id     = data.confluent_schema_registry_cluster.this.id
    registry_url    = data.confluent_schema_registry_cluster.this.rest_endpoint
    registry_key    = confluent_api_key.domain_schema_registry.id
    registry_secret = confluent_api_key.domain_schema_registry.secret
  }
}
