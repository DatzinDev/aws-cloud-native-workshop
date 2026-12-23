"""Reads ticket notifications from SQS and sends them with SES."""
import json
import os

import boto3

SENDER = os.environ["SENDER_EMAIL"]
ses = boto3.client("sesv2")

TEXTS = {
    "ticket_created": ("Ticket #{id} recibido", "Registramos el ticket #{id}. IT lo revisará pronto."),
    "ticket_due": ("Ticket #{id} por vencer", "El ticket #{id} llegó a su fecha de vencimiento."),
}


def handler(event, context):
    # An exception returns the message to the queue. After three attempts, SQS moves it to the DLQ.
    for record in event["Records"]:
        message = json.loads(record["body"])
        subject, body = (text.format(id=int(message["ticket_id"])) for text in TEXTS[message["type"]])
        response = ses.send_email(
            FromEmailAddress=SENDER,
            Destination={"ToAddresses": [message["recipient"]]},
            Content={"Simple": {"Subject": {"Data": subject}, "Body": {"Text": {"Data": body}}}},
        )
        # SQS can deliver a message twice, and then this email is sent twice.
        print(json.dumps({"type": message["type"], "ticket_id": message["ticket_id"], "ses_id": response["MessageId"]}))
