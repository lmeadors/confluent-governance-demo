resource "confluent_environment" "this" {
  display_name = var.environment
  stream_governance {
    package = var.schema_registry_config.package
  }
}

resource "confluent_kafka_cluster" "this" {
  availability = var.kafka_cluster_config.availability
  cloud        = "AWS"
  display_name = "main"
  region       = var.kafka_cluster_config.region
  basic {
  }
  environment {
    id = confluent_environment.this.id
  }
}

module "clickstream" {
  source      = "./clickstream"
  environment = var.environment
  depends_on  = [
    confluent_environment.this,
    confluent_kafka_cluster.this,
  ]
}
