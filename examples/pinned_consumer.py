# /// script
# requires-python = ">=3.12"
# dependencies = ["confluent-kafka[avro,schemaregistry]==2.16.2"]
# ///
"""Shows a consumer that stays on an older schema version reading a newer record.

Writes one order to orders.order_placed in development with the topic's latest schema, then
reads it back twice: with that schema, and pinned to value-1.0.0.avsc. The record stays in
the topic until its retention ends.

Run it while development is up, with an AWS login that may read the orders team's keys:

    mise exec uv -- uv run examples/pinned_consumer.py
"""

import subprocess
import sys
import time
import uuid
from pathlib import Path

from confluent_kafka import Consumer, Producer
from confluent_kafka.schema_registry import SchemaRegistryClient
from confluent_kafka.schema_registry.avro import AvroDeserializer, AvroSerializer
from confluent_kafka.serialization import MessageField, SerializationContext

TOPIC = "orders.order_placed"
PINNED = Path(__file__).parents[1] / "schemas/orders/order_placed/value-1.0.0.avsc"


def key(name):
    run = subprocess.run(
        ["aws", "--region", "us-west-2", "ssm", "get-parameter", "--with-decryption", "--name",
         f"/domains/orders/development/{name}", "--query", "Parameter.Value", "--output", "text"],
        capture_output=True, text=True)
    if run.returncode:
        sys.exit(f"Cannot read orders' {name}. Is development up?\n{run.stderr}")
    return run.stdout.strip()


kafka = {
    "bootstrap.servers": key("kafka_bootstrap_endpoint").removeprefix("SASL_SSL://"),
    "security.protocol": "SASL_SSL",
    "sasl.mechanisms": "PLAIN",
    "sasl.username": key("kafka_api_key"),
    "sasl.password": key("kafka_api_secret"),
    "log_level": 4,  # warnings and worse
}
registry = SchemaRegistryClient({
    "url": key("schema_registry_rest_endpoint"),
    "basic.auth.user.info": f"{key('schema_registry_api_key')}:{key('schema_registry_api_secret')}",
})
context = SerializationContext(TOPIC, MessageField.VALUE)

order_id = f"pinned-consumer-{uuid.uuid4().hex[:8]}"
order = {"order_id": order_id, "customer_id": "c1", "product_id": "p1", "quantity": 1,
         "placed_at": int(time.time() * 1000), "channel": "web"}
latest = registry.get_latest_version(f"{TOPIC}-value").schema
serialize = AvroSerializer(registry, latest, conf={"auto.register.schemas": False, "use.latest.version": True})
errors = []
producer = Producer(kafka)
producer.produce(TOPIC, key=order_id, value=serialize(order, context), on_delivery=lambda error, _: errors.append(error))
producer.flush(30)
if errors != [None]:
    sys.exit(f"The record was not written: {errors or 'timed out'}")

consumer = Consumer(kafka | {"group.id": f"orders.{order_id}", "auto.offset.reset": "earliest", "enable.auto.commit": False})
consumer.subscribe([TOPIC])
deadline = time.time() + 60
value = None
while value is None and time.time() < deadline:
    message = consumer.poll(2)
    if message and message.error():
        sys.exit(f"Cannot read {TOPIC}: {message.error()}")
    if message and message.key() == order_id.encode():
        value = message.value()
consumer.close()
if value is None:
    sys.exit("The record was not found.")

newest = AvroDeserializer(registry)(value, context)
pinned = AvroDeserializer(registry, PINNED.read_text())(value, context)
print("latest schema:  ", newest)
print("pinned to 1.0.0:", pinned)

if newest.get("channel") != "web":
    sys.exit("FAIL: the record was not written with 1.1.0. Has development adopted it?")
if "channel" in pinned or pinned["order_id"] != order_id:
    sys.exit("FAIL: the pinned consumer did not read the record as 1.0.0.")
print("PASS: the pinned consumer reads the newer record, without the field it does not know.")
