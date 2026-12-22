# Throwaway test of cross-domain read grants.
# Uses the Cloud API key from CONFLUENT_CLOUD_API_KEY and CONFLUENT_CLOUD_API_SECRET.
#
# customers owns customers.*; orders owns orders.* and may READ customers.customer only.
terraform {
  required_providers {
    confluent = {
      source  = "confluentinc/confluent"
      version = "~> 2.0"
    }
  }
}

provider "confluent" {}

resource "confluent_environment" "this" {
  display_name = "spike-read-grant"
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

locals {
  kafka_owner_ops = ["CREATE", "DELETE", "DESCRIBE", "ALTER", "DESCRIBE_CONFIGS", "ALTER_CONFIGS", "READ", "WRITE"]
  domains         = toset(["customers", "orders"])
  sr_crn          = data.confluent_schema_registry_cluster.this.resource_name

  # domain -> list of topics it may read in other domains
  read_grants = {
    orders = ["customers.customer"]
  }
  read_grant_pairs = flatten([
    for d, topics in local.read_grants : [for t in topics : { domain = d, topic = t }]
  ])

  own_acls = flatten([
    for d in local.domains : [for op in local.kafka_owner_ops : { domain = d, op = op }]
  ])
}

# Cluster admin: only used to create ACLs and topics, never given to a domain.
resource "confluent_service_account" "admin" {
  display_name = "spike-rg-admin"
}

resource "confluent_role_binding" "admin" {
  principal   = "User:${confluent_service_account.admin.id}"
  role_name   = "CloudClusterAdmin"
  crn_pattern = confluent_kafka_cluster.this.rbac_crn
}

resource "confluent_api_key" "admin" {
  display_name = "spike-rg-admin"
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

resource "confluent_service_account" "domain" {
  for_each     = local.domains
  display_name = "spike-rg-${each.key}"
}

# Each domain owns its own prefix, topics and consumer groups.
resource "confluent_kafka_acl" "own_topics" {
  for_each = { for a in local.own_acls : "${a.domain}-${a.op}" => a }

  kafka_cluster {
    id = confluent_kafka_cluster.this.id
  }
  resource_type = "TOPIC"
  resource_name = "${each.value.domain}."
  pattern_type  = "PREFIXED"
  principal     = "User:${confluent_service_account.domain[each.value.domain].id}"
  host          = "*"
  operation     = each.value.op
  permission    = "ALLOW"
  rest_endpoint = confluent_kafka_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.admin.id
    secret = confluent_api_key.admin.secret
  }
}

resource "confluent_kafka_acl" "own_groups" {
  for_each = local.domains

  kafka_cluster {
    id = confluent_kafka_cluster.this.id
  }
  resource_type = "GROUP"
  resource_name = "${each.key}."
  pattern_type  = "PREFIXED"
  principal     = "User:${confluent_service_account.domain[each.key].id}"
  host          = "*"
  operation     = "READ"
  permission    = "ALLOW"
  rest_endpoint = confluent_kafka_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.admin.id
    secret = confluent_api_key.admin.secret
  }
}

resource "confluent_role_binding" "own_subjects" {
  for_each    = local.domains
  principal   = "User:${confluent_service_account.domain[each.key].id}"
  role_name   = "ResourceOwner"
  crn_pattern = "${local.sr_crn}/subject=${each.key}.*"
}

# The thing under test: a literal READ on one topic, and DeveloperRead on its value subject.
resource "confluent_kafka_acl" "read_grant" {
  for_each = { for g in local.read_grant_pairs : "${g.domain}-${g.topic}" => g }

  kafka_cluster {
    id = confluent_kafka_cluster.this.id
  }
  resource_type = "TOPIC"
  resource_name = each.value.topic
  pattern_type  = "LITERAL"
  principal     = "User:${confluent_service_account.domain[each.value.domain].id}"
  host          = "*"
  operation     = "READ"
  permission    = "ALLOW"
  rest_endpoint = confluent_kafka_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.admin.id
    secret = confluent_api_key.admin.secret
  }
}

resource "confluent_role_binding" "read_grant" {
  for_each    = { for g in local.read_grant_pairs : "${g.domain}-${g.topic}" => g }
  principal   = "User:${confluent_service_account.domain[each.value.domain].id}"
  role_name   = "DeveloperRead"
  crn_pattern = "${local.sr_crn}/subject=${each.value.topic}-value"
}

resource "confluent_api_key" "kafka" {
  for_each     = local.domains
  display_name = "spike-rg-${each.key}-kafka"
  owner {
    id          = confluent_service_account.domain[each.key].id
    api_version = confluent_service_account.domain[each.key].api_version
    kind        = confluent_service_account.domain[each.key].kind
  }
  managed_resource {
    id          = confluent_kafka_cluster.this.id
    api_version = confluent_kafka_cluster.this.api_version
    kind        = confluent_kafka_cluster.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [confluent_kafka_acl.own_topics, confluent_kafka_acl.own_groups, confluent_kafka_acl.read_grant]
}

resource "confluent_api_key" "registry" {
  for_each     = local.domains
  display_name = "spike-rg-${each.key}-sr"
  owner {
    id          = confluent_service_account.domain[each.key].id
    api_version = confluent_service_account.domain[each.key].api_version
    kind        = confluent_service_account.domain[each.key].kind
  }
  managed_resource {
    id          = data.confluent_schema_registry_cluster.this.id
    api_version = data.confluent_schema_registry_cluster.this.api_version
    kind        = data.confluent_schema_registry_cluster.this.kind
    environment {
      id = confluent_environment.this.id
    }
  }
  depends_on = [confluent_role_binding.own_subjects, confluent_role_binding.read_grant]
}

# Topics are created with the admin key here only to keep the test short;
# a domain creating its own topics was already proven in the first spike.
resource "confluent_kafka_topic" "this" {
  for_each = toset(["customers.customer", "customers.private"])
  kafka_cluster {
    id = confluent_kafka_cluster.this.id
  }
  topic_name       = each.key
  partitions_count = 1
  rest_endpoint    = confluent_kafka_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.admin.id
    secret = confluent_api_key.admin.secret
  }
}

output "access" {
  sensitive = true
  value = {
    bootstrap    = replace(confluent_kafka_cluster.this.bootstrap_endpoint, "SASL_SSL://", "")
    registry_url = data.confluent_schema_registry_cluster.this.rest_endpoint
    domains = {
      for d in local.domains : d => {
        kafka_key       = confluent_api_key.kafka[d].id
        kafka_secret    = confluent_api_key.kafka[d].secret
        registry_key    = confluent_api_key.registry[d].id
        registry_secret = confluent_api_key.registry[d].secret
      }
    }
  }
}
