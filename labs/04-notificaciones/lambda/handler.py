"""Lambda entry point: reads ticket events from SQS and sends them with SES.

The decisions (texts, duplicates, stale reminders) live in app/worker.py, shared with the local worker.
Only the two ends change: SQS instead of RabbitMQ, SES instead of SMTP.
"""
import json
import logging

import boto3

from app import worker

logging.getLogger().setLevel(logging.INFO)
ses = boto3.client("sesv2")


def send(recipient, subject, body):
    ses.send_email(
        FromEmailAddress=worker.SENDER,
        Destination={"ToAddresses": [recipient]},
        Content={"Simple": {"Subject": {"Data": subject}, "Body": {"Text": {"Data": body}}}},
    )


def handler(event, context):
    # An exception returns the message to the queue. After three attempts, SQS moves it to the DLQ.
    for record in event["Records"]:
        worker.process(json.loads(record["body"]), send)
