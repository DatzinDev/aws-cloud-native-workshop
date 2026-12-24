"""Ticket rules shared by the API and, in stage 10, the worker that receives external alerts."""
import os
from datetime import timedelta

from . import cache, notifications
from .database import Ticket, now

TICKET_DUE_MINUTES = int(os.getenv("TICKET_DUE_MINUTES", "1440"))


def create_ticket(db, user_id, subject, description, source=None, external_id=None):
    ticket = Ticket(
        subject=subject, description=description, user_id=user_id, source=source, external_id=external_id,
        due_at=now() + timedelta(minutes=TICKET_DUE_MINUTES),
    )
    db.add(ticket)
    db.commit()
    db.refresh(ticket)
    # After the commit: the ticket exists even if the cache or the queue fail.
    cache.invalidate(ticket)
    notifications.ticket_created(ticket)
    return ticket
