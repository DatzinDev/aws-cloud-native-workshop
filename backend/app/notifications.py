"""Email notifications (session 4). Without QUEUE_URL, nothing is sent."""
import json
import logging
import os

import boto3
from botocore.config import Config

QUEUE_URL = os.getenv("QUEUE_URL")
QUEUE_ARN = os.getenv("QUEUE_ARN")
SCHEDULE_GROUP = os.getenv("SCHEDULE_GROUP")
SCHEDULER_ROLE_ARN = os.getenv("SCHEDULER_ROLE_ARN")
NOTIFY_EMAIL = os.getenv("NOTIFY_EMAIL")

logger = logging.getLogger("uvicorn.error")

# Short timeouts: a slow AWS call must not hold the user's request.
AWS_CONFIG = Config(connect_timeout=2, read_timeout=3, retries={"total_max_attempts": 2})
sqs = boto3.client("sqs", config=AWS_CONFIG) if QUEUE_URL else None
scheduler = boto3.client("scheduler", config=AWS_CONFIG) if QUEUE_URL else None


def message(kind, ticket):
    return json.dumps({"type": kind, "ticket_id": ticket.id, "recipient": NOTIFY_EMAIL})


def ticket_created(ticket):
    """Call after commit. The ticket is already saved, so a failure here is only logged.

    ponytail: a crash between commit and send loses the email; use a transactional outbox if that matters.
    """
    if not QUEUE_URL:
        return
    try:
        sqs.send_message(QueueUrl=QUEUE_URL, MessageBody=message("ticket_created", ticket))
    except Exception:
        logger.exception("Could not queue the email for ticket %s", ticket.id)
    try:
        scheduler.create_schedule(
            Name=f"ticket-{ticket.id}",
            GroupName=SCHEDULE_GROUP,
            ScheduleExpression=f"at({ticket.due_at:%Y-%m-%dT%H:%M:%S})",
            ScheduleExpressionTimezone="UTC",
            FlexibleTimeWindow={"Mode": "OFF"},
            ActionAfterCompletion="DELETE",
            Target={"Arn": QUEUE_ARN, "RoleArn": SCHEDULER_ROLE_ARN, "Input": message("ticket_due", ticket)},
        )
    except Exception:
        logger.exception("Could not schedule the reminder for ticket %s", ticket.id)


def ticket_resolved(ticket):
    if not QUEUE_URL:
        return
    try:
        scheduler.delete_schedule(Name=f"ticket-{ticket.id}", GroupName=SCHEDULE_GROUP)
    except scheduler.exceptions.ResourceNotFoundException:
        pass  # Already sent, or already cancelled.
    except Exception:
        logger.exception("Could not cancel the reminder for ticket %s", ticket.id)
