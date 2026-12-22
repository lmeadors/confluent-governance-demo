"""Throwaway check of cross-domain read grants. Prints results only, never secrets.

Usage: python -I check.py <terraform binary> <terraform dir>
"""
import base64
import json
import subprocess
import sys
import time
import urllib.error
import urllib.request
import uuid

from confluent_kafka import Consumer, KafkaError, KafkaException, Producer

tf, tfdir = sys.argv[1], sys.argv[2]
out = json.loads(subprocess.run([tf, f"-chdir={tfdir}", "output", "-json", "access"],
                                capture_output=True, text=True, check=True).stdout)
bootstrap, registry = out["bootstrap"], out["registry_url"]
creds = out["domains"]
results = []


def record(name, expected, actual, detail=""):
    ok = expected == actual
    results.append(ok)
    print(f"{'PASS' if ok else 'FAIL'}  {name}: expected {expected}, got {actual} {detail}".rstrip())


def kconf(domain):
    return {"bootstrap.servers": bootstrap, "security.protocol": "SASL_SSL", "sasl.mechanisms": "PLAIN",
            "sasl.username": creds[domain]["kafka_key"], "sasl.password": creds[domain]["kafka_secret"]}


def sr(domain, method, path, body=None):
    c = creds[domain]
    token = base64.b64encode(f"{c['registry_key']}:{c['registry_secret']}".encode()).decode()
    req = urllib.request.Request(registry + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": f"Basic {token}",
                                          "Content-Type": "application/vnd.schemaregistry.v1+json"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status, json.loads(r.read() or b"null")
    except urllib.error.HTTPError as e:
        return e.code, None


def retry(fn, want, attempts=12, delay=15):
    """Keys and role bindings take a while to propagate."""
    for _ in range(attempts):
        got = fn()
        if got[0] == want:
            return got
        time.sleep(delay)
    return got


def produce(domain, topic, value):
    p = Producer({**kconf(domain), "message.timeout.ms": 20000})
    errs = []
    p.produce(topic, value=value, on_delivery=lambda e, m: errs.append(e))
    p.flush(30)
    e = errs[0] if errs else "timeout"
    return ("ok", None) if e is None else (str(e.code() if hasattr(e, "code") else e), e)


def consume(domain, topic, group):
    c = Consumer({**kconf(domain), "group.id": group, "auto.offset.reset": "earliest"})
    c.subscribe([topic])
    deadline = time.time() + 45
    try:
        while time.time() < deadline:
            m = c.poll(2)
            if m is None:
                continue
            if m.error():
                if m.error().code() == KafkaError._PARTITION_EOF:
                    continue
                return (str(m.error().code()), m.error())
            return ("ok", m.value())
        return ("no message", None)
    except KafkaException as e:
        return (str(e.args[0].code()), e)
    finally:
        c.close()


schema = {"schema": json.dumps({"type": "record", "name": "Customer",
                                "fields": [{"name": "id", "type": "string"}]})}

# Setup by the producing domain, with its own keys.
s, body = retry(lambda: sr("customers", "POST", "/subjects/customers.customer-value/versions", schema), 200)
record("customers registers customers.customer-value", 200, s)
schema_id = body["id"] if body else None
s, _ = retry(lambda: sr("customers", "POST", "/subjects/customers.private-value/versions", schema), 200)
record("customers registers customers.private-value", 200, s)
msg = f"spike-{uuid.uuid4()}".encode()
record("customers produces to customers.customer", "ok", retry(lambda: produce("customers", "customers.customer", msg), "ok")[0])
record("customers produces to customers.private", "ok", produce("customers", "customers.private", b"private")[0])

# The grant, from the reading domain's side.
s, _ = retry(lambda: sr("orders", "GET", "/subjects/customers.customer-value/versions/latest"), 200)
record("orders reads granted subject", 200, s)
record("orders reads granted schema by id", 200, sr("orders", "GET", f"/schemas/ids/{schema_id}")[0])
record("orders cannot write granted subject", 403,
       sr("orders", "POST", "/subjects/customers.customer-value/versions", schema)[0])
record("orders cannot read ungranted subject", 403,
       sr("orders", "GET", "/subjects/customers.private-value/versions/latest")[0])

got, val = retry(lambda: consume("orders", "customers.customer", f"orders.spike-{uuid.uuid4().hex[:6]}"), "ok", attempts=4)
record("orders consumes granted topic with own group", "ok", got, "(same message)" if val == msg else "")
record("orders cannot produce to granted topic", "TOPIC_AUTHORIZATION_FAILED",
       produce("orders", "customers.customer", b"nope")[0])
record("orders cannot consume ungranted topic", "TOPIC_AUTHORIZATION_FAILED",
       consume("orders", "customers.private", f"orders.spike-{uuid.uuid4().hex[:6]}")[0])
record("orders cannot use another domain's group", "GROUP_AUTHORIZATION_FAILED",
       consume("orders", "customers.customer", "customers.spike")[0])

print(f"\n{sum(results)}/{len(results)} passed")
