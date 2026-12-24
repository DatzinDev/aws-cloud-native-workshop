"""Queues a reminder for every ticket that is due and still not resolved.

Cron runs this once a minute (python -m app.reminders) until stage 05, where EventBridge Scheduler
replaces it. It talks to the database and the queue directly; there is no public endpoint.
"""
import logging

from sqlalchemy import select

from . import notifications
from .database import Session, Ticket, now

logger = logging.getLogger("reminders")


def run():
    """Returns how many reminders were queued."""
    queued = 0
    with Session() as db:
        due = select(Ticket).where(Ticket.status != "resolved", Ticket.due_at <= now(), Ticket.reminded_at.is_(None))
        for ticket in db.scalars(due).all():
            try:
                if not notifications.publish("ticket_due", ticket):
                    return queued  # No queue configured.
            except Exception:
                logger.exception("Could not queue the reminder for ticket %s; the next run retries", ticket.id)
                continue
            # ponytail: two cron processes at once would both queue it; the worker's sent_events check absorbs that.
            ticket.reminded_at = now()
            db.commit()
            queued += 1
    return queued


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(message)s")
    logging.getLogger("pika").setLevel(logging.WARNING)
    logger.info("Reminders queued: %s", run())
