"""Ticket events. Each variable turns on one piece, so every stage of the workshop changes one thing:

RABBITMQ_URL    queue in RabbitMQ (stages 00 to 03)
QUEUE_URL       queue in SQS (stage 04 on); wins over RABBITMQ_URL
SCHEDULE_GROUP  one EventBridge schedule per ticket (stage 05 on); before that, cron finds due tickets
"""
import json
import logging
import os

import boto3
import pika
from botocore.config import Config

from .database import now

RABBITMQ_URL = os.getenv("RABBITMQ_URL")
QUEUE_URL = os.getenv("QUEUE_URL")
QUEUE_ARN = os.getenv("QUEUE_ARN")
SCHEDULE_GROUP = os.getenv("SCHEDULE_GROUP")
SCHEDULER_ROLE_ARN = os.getenv("SCHEDULER_ROLE_ARN")
NOTIFY_EMAIL = os.getenv("NOTIFY_EMAIL")
RABBITMQ_QUEUE = "notifications"

logger = logging.getLogger("uvicorn.error")

# Short timeouts: a slow AWS call must not hold the user's request.
AWS_CONFIG = Config(connect_timeout=2, read_timeout=3, retries={"total_max_attempts": 2})
sqs = boto3.client("sqs", config=AWS_CONFIG) if QUEUE_URL else None
scheduler = boto3.client("scheduler", config=AWS_CONFIG) if SCHEDULE_GROUP else None


def message(kind, ticket):
    """The same contract for RabbitMQ and SQS. event_id is stable, so a repeated message can be recognised."""
    return json.dumps(
        {"type": kind, "event_id": f"{kind}:{ticket.id}", "ticket_id": ticket.id, "recipient": NOTIFY_EMAIL}
    )


def rabbitmq_parameters():
    parameters = pika.URLParameters(RABBITMQ_URL)
    parameters.socket_timeout = 3
    parameters.blocked_connection_timeout = 3
    return parameters


def publish(kind, ticket):
    """Queues one event. Returns False when no queue is configured; raises when the queue fails."""
    if QUEUE_URL:
        sqs.send_message(QueueUrl=QUEUE_URL, MessageBody=message(kind, ticket))
    elif RABBITMQ_URL:
        # ponytail: one connection per message; keep a connection open if the volume ever needs it.
        with pika.BlockingConnection(rabbitmq_parameters()) as connection:
            channel = connection.channel()
            channel.queue_declare(RABBITMQ_QUEUE, durable=True)
            channel.basic_publish("", RABBITMQ_QUEUE, message(kind, ticket), pika.BasicProperties(delivery_mode=2))
    else:
        return False
    return True


def schedule(ticket):
    if not scheduler or ticket.status == "resolved" or ticket.due_at <= now():
        return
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
    except scheduler.exceptions.ConflictException:
        pass  # Already scheduled.
    except Exception:
        logger.exception("Could not schedule the reminder for ticket %s", ticket.id)


def ticket_created(ticket):
    """Call after commit. The ticket is already saved, so a failure here is only logged.

    ponytail: a crash between commit and send loses the email; use a transactional outbox if that matters.
    """
    try:
        publish("ticket_created", ticket)
    except Exception:
        logger.exception("Could not queue the email for ticket %s", ticket.id)
    schedule(ticket)


def ticket_updated(ticket):
    """Call after commit. A resolved ticket needs no reminder; a reopened one needs it back."""
    if not scheduler:
        return
    if ticket.status != "resolved":
        return schedule(ticket)
    try:
        scheduler.delete_schedule(Name=f"ticket-{ticket.id}", GroupName=SCHEDULE_GROUP)
    except scheduler.exceptions.ResourceNotFoundException:
        pass  # Already sent, or already cancelled.
    except Exception:
        logger.exception("Could not cancel the reminder for ticket %s", ticket.id)
