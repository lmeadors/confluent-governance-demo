resource "confluent_kafka_topic" "user_event" {
  topic_name       = "user_event"
  partitions_count = var.user_event_partition_count
  kafka_cluster {
    id = data.confluent_kafka_cluster.this.id
  }
  rest_endpoint = data.confluent_kafka_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.kafka_broker.id
    secret = confluent_api_key.kafka_broker.secret
  }
  depends_on = [
    confluent_kafka_topic.user_event,
    confluent_role_binding.kafka_broker,
    confluent_role_binding.schema_registry,
    confluent_service_account.this,
  ]
}

resource "confluent_schema" "user_event" {
  subject_name = "user_event-value"
  format       = "AVRO"
  schema       = file("clickstream/schema/ecommerce_user_event.avsc")
  schema_registry_cluster {
    id = data.confluent_schema_registry_cluster.this.id
  }
  rest_endpoint = data.confluent_schema_registry_cluster.this.rest_endpoint
  credentials {
    key    = confluent_api_key.schema_registry.id
    secret = confluent_api_key.schema_registry.secret
  }
  depends_on = [
    confluent_kafka_topic.user_event,
    confluent_role_binding.kafka_broker,
    confluent_role_binding.schema_registry,
    confluent_service_account.this,
  ]
}
