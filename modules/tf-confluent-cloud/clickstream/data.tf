data "confluent_environment" "this" {
  display_name = var.environment
}

data "confluent_kafka_cluster" "this" {
  display_name = "main"
  environment {
    id = data.confluent_environment.this.id
  }
}

data "confluent_schema_registry_cluster" "this" {
  environment {
    id = data.confluent_environment.this.id
  }
}
