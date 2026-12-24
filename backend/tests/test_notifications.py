import importlib.util
import json
import os
import unittest
from datetime import datetime
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

import boto3
from botocore.stub import Stubber

from app import notifications

TICKET = SimpleNamespace(id=7, status="open", due_at=datetime(2030, 1, 2, 3, 4, 5, 678))


def body(kind):
    return json.dumps({"type": kind, "event_id": f"{kind}:7", "ticket_id": 7, "recipient": "me@example.com"})


def client(service):
    return boto3.client(service, region_name="us-east-1", aws_access_key_id="test", aws_secret_access_key="test")


class NotificationTests(unittest.TestCase):
    def setUp(self):
        self.sqs, self.scheduler = client("sqs"), client("scheduler")
        self.sqs_stub, self.scheduler_stub = Stubber(self.sqs), Stubber(self.scheduler)
        change = patch.multiple(
            notifications, QUEUE_URL="url", QUEUE_ARN="arn:queue", SCHEDULE_GROUP="group", SCHEDULER_ROLE_ARN="arn:aws:iam::1:role/r",
            NOTIFY_EMAIL="me@example.com", sqs=self.sqs, scheduler=self.scheduler,
        )
        for item in (self.sqs_stub, self.scheduler_stub, change):
            item.__enter__()
            self.addCleanup(item.__exit__, None, None, None)

    def done(self):
        self.sqs_stub.assert_no_pending_responses()
        self.scheduler_stub.assert_no_pending_responses()

    def schedule_params(self):
        return {
            "Name": "ticket-7", "GroupName": "group", "ScheduleExpression": "at(2030-01-02T03:04:05)", "ScheduleExpressionTimezone": "UTC",
            "FlexibleTimeWindow": {"Mode": "OFF"}, "ActionAfterCompletion": "DELETE",
            "Target": {"Arn": "arn:queue", "RoleArn": "arn:aws:iam::1:role/r", "Input": body("ticket_due")},
        }

    def test_created_sends_email_and_schedules_reminder(self):
        self.sqs_stub.add_response("send_message", {"MessageId": "1"}, {"QueueUrl": "url", "MessageBody": body("ticket_created")})
        self.scheduler_stub.add_response("create_schedule", {"ScheduleArn": "a"}, self.schedule_params())
        notifications.ticket_created(TICKET)
        self.done()

    def test_queue_failure_does_not_break_the_request_or_the_reminder(self):
        self.sqs_stub.add_client_error("send_message", "AccessDenied")
        self.scheduler_stub.add_response("create_schedule", {"ScheduleArn": "a"}, self.schedule_params())
        with self.assertLogs("uvicorn.error"):
            notifications.ticket_created(TICKET)
        self.done()

    def test_queue_without_scheduler(self):
        # Stage 04: SQS is on, EventBridge Scheduler is not yet.
        self.sqs_stub.add_response("send_message", {"MessageId": "1"})
        with patch.object(notifications, "scheduler", None):
            notifications.ticket_created(TICKET)
            notifications.ticket_updated(SimpleNamespace(id=7, status="resolved", due_at=TICKET.due_at))
        self.done()

    def test_resolved_tolerates_missing_schedule(self):
        self.scheduler_stub.add_client_error("delete_schedule", "ResourceNotFoundException")
        with self.assertNoLogs("uvicorn.error"):
            notifications.ticket_updated(SimpleNamespace(id=7, status="resolved", due_at=TICKET.due_at))
        self.done()

    def test_reopened_ticket_gets_its_reminder_back(self):
        self.scheduler_stub.add_client_error("create_schedule", "ConflictException")
        self.scheduler_stub.add_response("create_schedule", {"ScheduleArn": "a"}, self.schedule_params())
        with self.assertNoLogs("uvicorn.error"):
            notifications.ticket_updated(TICKET)  # Still scheduled: nothing to do.
            notifications.ticket_updated(TICKET)
            notifications.ticket_updated(SimpleNamespace(id=7, status="open", due_at=datetime(2000, 1, 1)))  # Past: no call.
        self.done()


class LambdaHandlerTests(unittest.TestCase):
    def setUp(self):
        path = Path(__file__).parents[2] / "labs/04-notificaciones/lambda/handler.py"
        spec = importlib.util.spec_from_file_location("handler", path)
        self.module = importlib.util.module_from_spec(spec)
        with patch.dict(os.environ, {"AWS_DEFAULT_REGION": "us-east-1"}):
            spec.loader.exec_module(self.module)
        self.module.ses = client("sesv2")
        change = patch.object(self.module.worker, "USE_DB", False)  # Stage 04: no database yet.
        change.start()
        self.addCleanup(change.stop)

    def run_handler(self, **message):
        self.module.handler({"Records": [{"body": json.dumps(message)}]}, None)

    def test_sends_email(self):
        with Stubber(self.module.ses) as stub:
            stub.add_response("send_email", {"MessageId": "1"})
            self.run_handler(type="ticket_due", event_id="ticket_due:7", ticket_id=7, recipient="me@example.com")
            stub.assert_no_pending_responses()

    def test_bad_messages_fail_so_sqs_can_retry(self):
        with self.assertRaises(KeyError):
            self.run_handler(type="unknown", event_id="x", ticket_id=7, recipient="me@example.com")
