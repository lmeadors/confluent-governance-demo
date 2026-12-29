# /// script
# requires-python = ">=3.12"
# dependencies = ["confluent-kafka[avro,schemaregistry]==2.16.2"]
# ///
"""Shows what the orders team can and cannot do in development, using its real credentials.

Run it while development is up, with an AWS login that may assume the development roles
(maintainer_arn in bootstrap/):

    mise exec uv -- uv run examples/check_boundary.py

It writes one test record each to customers.customer and products.product, then deletes them.
"""

import json
import os
import re
import subprocess
import sys
import time
import uuid
from pathlib import Path

from confluent_kafka import Consumer, KafkaException, Producer
from confluent_kafka.admin import AdminClient, NewTopic
from confluent_kafka.schema_registry import SchemaRegistryClient
from confluent_kafka.schema_registry.avro import AvroDeserializer, AvroSerializer
from confluent_kafka.schema_registry.error import SchemaRegistryError
from confluent_kafka.serialization import MessageField, SerializationContext

BUCKET = re.search(r'bucket\s*=\s*"([^"]+)"', (Path(__file__).parents[1] / "domains/root.hcl").read_text())[1]
RUN = f"boundary-check-{uuid.uuid4().hex[:8]}"
NOW = int(time.time() * 1000)
RECORDS = {
    "customers.customer": {"customer_id": RUN, "name": "Test", "country": "US", "updated_at": NOW},
    "products.product": {"product_id": RUN, "name": "Test", "price_cents": 1, "currency": "USD", "updated_at": NOW},
}
failures = 0


def check(what, want, got):
    global failures
    failures += got != want
    print("PASS" if got == want else "FAIL", f"{what}: {got}", "" if got == want else f"(expected {want})")


def aws(*args, env=None):
    return subprocess.run(["aws", "--region", "us-west-2", *args], env=env, capture_output=True, text=True)


def aws_result(*args, env):
    run = aws(*args, env=env)
    if run.returncode == 0:
        return "ok"
    return "denied" if re.search(r"AccessDenied|\(403\)", run.stderr) else run.stderr.strip()


class Team:
    """One domain, signed in with its own AWS role and the keys governance handed it."""

    def __init__(self, domain):
        self.domain = domain
        role = f"arn:aws:iam::{ACCOUNT}:role/governance-demo-{domain}-development-apply"
        login = aws("sts", "assume-role", "--role-arn", role, "--role-session-name", "boundary-check")
        if login.returncode:
            sys.exit(login.stderr)
        creds = json.loads(login.stdout)["Credentials"]
        self.env = {k: v for k, v in os.environ.items() if k != "AWS_PROFILE"} | {
            "AWS_ACCESS_KEY_ID": creds["AccessKeyId"],
            "AWS_SECRET_ACCESS_KEY": creds["SecretAccessKey"],
            "AWS_SESSION_TOKEN": creds["SessionToken"],
        }
        self.kafka = {
            "bootstrap.servers": self.key("kafka_bootstrap_endpoint").removeprefix("SASL_SSL://"),
            "security.protocol": "SASL_SSL",
            "sasl.mechanisms": "PLAIN",
            "sasl.username": self.key("kafka_api_key"),
            "sasl.password": self.key("kafka_api_secret"),
            "log_level": 4,  # warnings and worse
        }
        self.registry = {
            "url": self.key("schema_registry_rest_endpoint"),
            "basic.auth.user.info": f"{self.key('schema_registry_api_key')}:{self.key('schema_registry_api_secret')}",
        }
        self.schemas = SchemaRegistryClient(self.registry)

    def key(self, name):
        run = aws("ssm", "get-parameter", "--with-decryption", "--name", f"/domains/{self.domain}/development/{name}",
                  "--query", "Parameter.Value", "--output", "text", env=self.env)
        if run.returncode:
            sys.exit(f"Cannot read {self.domain}'s {name}. Is development up?\n{run.stderr}")
        return run.stdout.strip()

    def create_topic(self, name):
        """Asks Kafka whether this would be allowed, without creating anything."""
        admin = AdminClient(self.kafka)
        return kafka_result(admin.create_topics([NewTopic(name, 1)], validate_only=True)[name].result)

    def register(self, subject, schema):
        # A new client, because one that has read this schema answers from its cache.
        return registry_result(lambda: SchemaRegistryClient(self.registry).register_schema(subject, schema))

    def read_schema(self, subject):
        return registry_result(lambda: self.schemas.get_latest_version(subject))

    def write(self, topic, value):
        errors = []
        producer = Producer(self.kafka | {"message.timeout.ms": 20000})
        producer.produce(topic, key=RUN, value=value, on_delivery=lambda error, _: errors.append(error))
        producer.flush(30)
        if not errors:
            return "timed out"
        return errors[0].name() if errors[0] else "ok"

    def read(self, topic, group):
        """Reads until it finds this run's record. Returns the result and the record's value."""
        consumer = Consumer(self.kafka | {
            "group.id": group, "auto.offset.reset": "earliest", "enable.auto.commit": False,
        })
        consumer.subscribe([topic])
        deadline = time.time() + 45
        try:
            while time.time() < deadline:
                message = consumer.poll(2)
                if message is None:
                    continue
                if message.error():
                    return message.error().name(), None
                if message.key() == RUN.encode():
                    return "ok", message.value()
            return "record not found", None
        finally:
            consumer.close()


def kafka_result(action):
    try:
        action()
        return "ok"
    except KafkaException as error:
        return error.args[0].name()


def registry_result(action):
    try:
        action()
        return "ok"
    except SchemaRegistryError as error:
        return error.http_status_code


account = aws("sts", "get-caller-identity", "--query", "Account", "--output", "text")
if account.returncode:
    sys.exit(account.stderr)
ACCOUNT = account.stdout.strip()

orders = Team("orders")
owners = {"customers.customer": Team("customers"), "products.product": Team("products")}

print("\nIts own prefix")
check("create a topic named orders.*", "ok", orders.create_topic(f"orders.{RUN}"))
check("create a topic named customers.*", "TOPIC_AUTHORIZATION_FAILED", orders.create_topic(f"customers.{RUN}"))
check("create a topic named orders2.*", "TOPIC_AUTHORIZATION_FAILED", orders.create_topic(f"orders2.{RUN}"))

for topic, owner in owners.items():
    print(f"\n{topic}, which orders was granted read access to")
    subject = f"{topic}-value"
    schema = owner.schemas.get_latest_version(subject).schema
    context = SerializationContext(topic, MessageField.VALUE)
    serialize = AvroSerializer(owner.schemas, schema, conf={"auto.register.schemas": False, "use.latest.version": True})
    value = serialize(RECORDS[topic], context)

    check(f"{owner.domain} writes a record", "ok", owner.write(topic, value))
    try:
        result, received = orders.read(topic, "orders.boundary-check")
        check("read it", "ok", result)
        if received:
            record = AvroDeserializer(orders.schemas)(received, context)
            check("decode it with the schema", RUN, record[f"{owner.domain[:-1]}_id"])
        check("read its schema", "ok", orders.read_schema(subject))
        check("write to it", "TOPIC_AUTHORIZATION_FAILED", orders.write(topic, value))
        # The schema is unchanged, so this does no harm if it is ever allowed.
        check("register a schema for it", 403, orders.register(subject, schema))
        check(f"use a consumer group named {owner.domain}.*", "GROUP_AUTHORIZATION_FAILED",
              orders.read(topic, f"{owner.domain}.boundary-check")[0])
    finally:
        # An empty value deletes the record when the topic is compacted.
        check(f"{owner.domain} deletes the record", "ok", owner.write(topic, None))

print("\norders.order_placed, which customers was not granted")
customers = owners["customers.customer"]
check("customers reads it", "TOPIC_AUTHORIZATION_FAILED", customers.read("orders.order_placed", "customers.boundary-check")[0])
check("customers reads its schema", 403, customers.read_schema("orders.order_placed-value"))

print("\nAWS, with the orders role")
STATE = {
    "its own": ("ok", "domains/orders/development/order-placed"),
    "customers'": ("denied", "domains/customers/development/customer"),
    "governance's": ("denied", "governance/development/platform"),
}
for whose, (want, path) in STATE.items():
    check(f"read {whose} state", want, aws_result(
        "s3api", "head-object", "--bucket", BUCKET, "--key", f"{path}/terraform.tfstate", env=orders.env))
for name in ("/domains/customers/development/kafka_api_key", "/governance/confluent_cloud_api_key"):
    # --query keeps the value out of the output if this is ever allowed.
    check(f"read {name}", "denied", aws_result(
        "ssm", "get-parameter", "--name", name, "--query", "Parameter.Name", env=orders.env))

print(f"\n{failures} failed" if failures else "\nEverything behaved as expected.")
sys.exit(bool(failures))
