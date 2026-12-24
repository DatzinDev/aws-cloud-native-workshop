"""Turns queued ticket events into emails.

handle() is the shared logic. Locally this module consumes RabbitMQ and sends through SMTP
(python -m app.worker); from stage 04 a Lambda function calls process() with SQS messages and SES.
"""
import json
import logging
import os
import smtplib
import time
from email.message import EmailMessage

import pika

from . import notifications
from .database import SentEvent, Session, Ticket

# Stage 04 runs this code in Lambda without a database; stage 05 connects it.
USE_DB = bool(os.getenv("DB_HOST") or os.getenv("DATABASE_URL"))
SENDER = os.getenv("SENDER_EMAIL", "it-tickets@example.com")

logger = logging.getLogger("worker")

TEXTS = {
    "ticket_created": ("Ticket #{id} recibido", "Registramos el ticket #{id}. IT lo revisará pronto."),
    "ticket_due": ("Ticket #{id} por vencer", "El ticket #{id} llegó a su fecha de vencimiento."),
}


def handle(message, send, db=None):
    """Sends the email for one event. Returns False when there was nothing to send.

    An unknown or incomplete message raises, so the queue can retry it or set it aside.
    """
    subject, body = (text.format(id=int(message["ticket_id"])) for text in TEXTS[message["type"]])
    event_id = message["event_id"]
    log = {"event_id": event_id, "ticket_id": message["ticket_id"]}

    if db is not None:
        # Queues deliver at least once: the same event can arrive twice.
        if db.get(SentEvent, event_id):
            logger.info(json.dumps({**log, "result": "duplicate"}))
            return False
        # The reminder was queued in the past. Check that it still makes sense now.
        if message["type"] == "ticket_due":
            ticket = db.get(Ticket, message["ticket_id"])
            if ticket is None or ticket.status == "resolved":
                logger.info(json.dumps({**log, "result": "stale"}))
                return False

    send(message["recipient"], subject, body)
    if db is not None:
        # ponytail: a crash between send and commit repeats the email on retry. Exactly-once does not exist here.
        db.add(SentEvent(event_id=event_id))
        db.commit()
    logger.info(json.dumps({**log, "result": "sent"}))
    return True


def process(message, send):
    if not USE_DB:
        return handle(message, send)
    with Session() as db:
        return handle(message, send, db)


def send_smtp(recipient, subject, body):
    email = EmailMessage()
    email["From"], email["To"], email["Subject"] = SENDER, recipient, subject
    email.set_content(body)
    with smtplib.SMTP(os.getenv("SMTP_HOST", "localhost"), int(os.getenv("SMTP_PORT", "1025")), timeout=10) as smtp:
        smtp.send_message(email)


def main():
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    logging.getLogger("pika").setLevel(logging.WARNING)
    connection = pika.BlockingConnection(pika.URLParameters(notifications.RABBITMQ_URL))
    channel = connection.channel()
    channel.queue_declare(notifications.RABBITMQ_QUEUE, durable=True)
    channel.basic_qos(prefetch_count=1)
    logger.info("Waiting for messages")
    for method, _, body in channel.consume(notifications.RABBITMQ_QUEUE):
        try:
            process(json.loads(body), send_smtp)
        except (KeyError, ValueError, TypeError):
            # ponytail: a bad message is logged and dropped. SQS gives us a dead-letter queue in stage 04.
            logger.exception("Dropping a message that cannot be processed: %r", body)
            channel.basic_nack(method.delivery_tag, requeue=False)
        except Exception:
            logger.exception("Could not send; the message goes back to the queue")
            time.sleep(5)
            channel.basic_nack(method.delivery_tag, requeue=True)
        else:
            channel.basic_ack(method.delivery_tag)


if __name__ == "__main__":
    main()
