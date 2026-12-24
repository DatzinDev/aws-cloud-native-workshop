"""Stage 10: alerts from external systems."""
import importlib.util
import json
import os
import unittest
from pathlib import Path
from unittest.mock import patch

import boto3
from botocore.stub import ANY, Stubber

from app import tickets
from app.database import Base, Session, Ticket, User, engine

LAMBDA = Path(__file__).parents[2] / "labs/10-integracion/lambda"
ALERT = {"source": "monitoreo", "external_id": "disk-42", "subject": "Disco lleno", "description": "srv-01 al 95 %"}


def load(name):
    spec = importlib.util.spec_from_file_location(name, LAMBDA / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    with patch.dict(os.environ, {"AWS_DEFAULT_REGION": "us-east-1"}):
        spec.loader.exec_module(module)
    return module


class AlertTests(unittest.TestCase):
    def setUp(self):
        Base.metadata.create_all(engine)

    def test_same_alert_creates_one_ticket(self):
        handler = load("ingest").handler
        event = {"Records": [{"body": json.dumps({**ALERT, "correlation_id": "abc"})}]}
        with self.assertLogs("ingest") as logs:
            handler(event, None)
            handler(event, None)  # SQS delivered it twice, or the sender retried.
        self.assertIn('"created"', logs.output[0])
        self.assertIn('"duplicate"', logs.output[1])
        with Session() as db:
            found = db.query(Ticket).filter_by(source="monitoreo", external_id="disk-42").all()
            self.assertEqual(len(found), 1)
            owner = db.get(User, found[0].user_id)
            self.assertEqual((owner.email, owner.role, owner.password_hash), (tickets.INTEGRATION_OWNER, "User", None))

    def test_another_alert_is_another_ticket(self):
        with Session() as db:
            first, _ = tickets.create_from_alert(db, {**ALERT, "external_id": "cpu-1"})
            second, created = tickets.create_from_alert(db, {**ALERT, "external_id": "cpu-2"})
            self.assertTrue(created)
            self.assertNotEqual(first.id, second.id)


class EntryTests(unittest.TestCase):
    def setUp(self):
        self.entry = load("entry")
        self.entry.sqs = boto3.client("sqs", region_name="us-east-1", aws_access_key_id="test", aws_secret_access_key="test")
        change = patch.dict(os.environ, {"INGEST_QUEUE_URL": "url"})
        change.start()
        self.addCleanup(change.stop)

    def call(self, body):
        return self.entry.handler({"body": body, "requestContext": {"requestId": "req-1"}}, None)

    def test_valid_alert_is_queued_before_answering_202(self):
        with Stubber(self.entry.sqs) as stub:
            stub.add_response("send_message", {"MessageId": "1"}, {"QueueUrl": "url", "MessageBody": ANY})
            answer = self.call(json.dumps({**ALERT, "subject": "  Disco lleno  ", "ignored": True}))
            stub.assert_no_pending_responses()
        self.assertEqual(answer["statusCode"], 202)
        self.assertEqual(json.loads(answer["body"])["correlation_id"], "req-1")

    def test_queue_failure_is_not_answered_as_accepted(self):
        with Stubber(self.entry.sqs) as stub:
            stub.add_client_error("send_message", "AccessDenied")
            with self.assertRaises(Exception):
                self.call(json.dumps(ALERT))

    def test_invalid_alerts_are_rejected_without_queueing(self):
        bad = [
            None, "", "no es json", "[1]", json.dumps({**ALERT, "subject": " "}), json.dumps({**ALERT, "subject": 5}),
            json.dumps({**ALERT, "description": "x" * 4001}), json.dumps({**ALERT, "source": "Mi Sistema"}),
            json.dumps({key: value for key, value in ALERT.items() if key != "external_id"}), "x" * 16_001,
        ]
        with Stubber(self.entry.sqs) as stub:  # No response queued: any call to SQS fails the test.
            for body in bad:
                with self.subTest(body=str(body)[:30]):
                    self.assertEqual(self.call(body)["statusCode"], 400)
            stub.assert_no_pending_responses()
