"""Front door for external systems: checks an alert and queues it. It never touches the database.

API Gateway has already authenticated the caller (IAM) before this code runs.
"""
import base64
import json
import os
import re

import boto3

sqs = boto3.client("sqs")

LIMITS = {"source": 40, "external_id": 120, "subject": 120, "description": 4000}
MAX_BODY = 16_000


def validate(body):
    """Returns the clean alert, or raises ValueError with a message for the caller."""
    if not body or len(body) > MAX_BODY:
        raise ValueError("El cuerpo es obligatorio y admite hasta 16 KB")
    try:
        data = json.loads(body)
    except ValueError:
        raise ValueError("El cuerpo debe ser JSON") from None
    if not isinstance(data, dict):
        raise ValueError("El cuerpo debe ser un objeto JSON")
    alert = {}
    for field, limit in LIMITS.items():
        value = data.get(field)
        if not isinstance(value, str) or not value.strip() or len(value.strip()) > limit:
            raise ValueError(f"'{field}' es obligatorio y admite hasta {limit} caracteres")
        alert[field] = value.strip()
    if not re.fullmatch(r"[a-z0-9-]+", alert["source"]):
        raise ValueError("'source' solo admite minúsculas, números y guiones")
    return alert


def response(status, body):
    return {"statusCode": status, "headers": {"Content-Type": "application/json"}, "body": json.dumps(body)}


def handler(event, context):
    body = event.get("body")
    if body and event.get("isBase64Encoded"):
        body = base64.b64decode(body).decode("utf-8", "replace")
    try:
        alert = validate(body)
    except ValueError as error:
        return response(400, {"detail": str(error)})

    # One id follows the alert through both functions' logs.
    alert["correlation_id"] = event["requestContext"]["requestId"]
    # If the queue fails, this raises and the caller gets a 500: we never answer 202 for something we did not keep.
    sqs.send_message(QueueUrl=os.environ["INGEST_QUEUE_URL"], MessageBody=json.dumps(alert))
    print(json.dumps({key: alert[key] for key in ("correlation_id", "source", "external_id")} | {"result": "queued"}))
    # 202: accepted, not created. The ticket appears when the worker processes the queue.
    return response(202, {"status": "accepted", "correlation_id": alert["correlation_id"]})
