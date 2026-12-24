"""Turns queued alerts into tickets, with the same rules the web app uses (app/tickets.py).

Creating the ticket also queues its email and schedules its reminder, exactly as a ticket made in the browser.
"""
import json
import logging

from app import tickets
from app.database import Session

logging.getLogger().setLevel(logging.INFO)
logger = logging.getLogger("ingest")


def handler(event, context):
    # An exception returns the message to the queue. After three attempts, SQS moves it to the DLQ.
    for record in event["Records"]:
        alert = json.loads(record["body"])
        with Session() as db:
            ticket, created = tickets.create_from_alert(db, alert)
            result = {"ticket_id": ticket.id, "result": "created" if created else "duplicate"}
        logger.info(json.dumps({"correlation_id": alert.get("correlation_id"), **result}))
