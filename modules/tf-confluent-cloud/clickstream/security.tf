resource "confluent_service_account" "this" {
  display_name = "${var.environment}-service-account"
}

resource "confluent_role_binding" "kafka_broker" {
  principal   = "User:${confluent_service_account.this.id}"
  role_name   = "CloudClusterAdmin"
  crn_pattern = data.confluent_kafka_cluster.this.rbac_crn
  depends_on = [
    confluent_service_account.this,
  ]
}

resource "confluent_role_binding" "schema_registry" {
  principal   = "User:${confluent_service_account.this.id}"
  role_name   = "ResourceOwner"
  crn_pattern = "${data.confluent_schema_registry_cluster.this.resource_name}/subject=*"
  depends_on = [
    confluent_service_account.this,
  ]
}

resource "confluent_api_key" "kafka_broker" {
  display_name = "${var.environment}-api-key-broker"
  description  = "${var.environment} api key for kafka broker"
  owner {
    api_version = confluent_service_account.this.api_version
    id          = confluent_service_account.this.id
    kind        = confluent_service_account.this.kind
  }
  managed_resource {
    environment {
      id = data.confluent_environment.this.id
    }
    api_version = data.confluent_kafka_cluster.this.api_version
    id          = data.confluent_kafka_cluster.this.id
    kind        = data.confluent_kafka_cluster.this.kind
  }
  depends_on = [
    confluent_service_account.this,
  ]
}

resource "confluent_api_key" "schema_registry" {
  display_name = "${var.environment}-api-key-sr"
  description  = "${var.environment} api key for schema registry"
  owner {
    id          = confluent_service_account.this.id
    api_version = confluent_service_account.this.api_version
    kind        = confluent_service_account.this.kind
  }
  managed_resource {
    id          = data.confluent_schema_registry_cluster.this.id
    api_version = data.confluent_schema_registry_cluster.this.api_version
    kind        = data.confluent_schema_registry_cluster.this.kind
    environment {
      id = data.confluent_environment.this.id
    }
  }
}
