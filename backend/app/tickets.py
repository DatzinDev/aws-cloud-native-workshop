"""Ticket rules shared by the API and, in stage 10, the worker that receives external alerts."""
import os
from datetime import timedelta

from sqlalchemy import select
from sqlalchemy.exc import IntegrityError

from . import cache, notifications
from .database import Ticket, User, now

TICKET_DUE_MINUTES = int(os.getenv("TICKET_DUE_MINUTES", "1440"))
# Tickets opened by external systems belong to this account. It has no password, so nobody signs in as it.
INTEGRATION_OWNER = os.getenv("INTEGRATION_OWNER_EMAIL", "monitoreo@example.com")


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


def create_from_alert(db, alert):
    """Opens the ticket for an external alert, once. Returns (ticket, created).

    The queue can deliver the same alert twice, and the sender can retry it: source + external_id
    identify it, and the unique constraint settles two deliveries that arrive at the same time.
    """
    same_alert = select(Ticket).where(Ticket.source == alert["source"], Ticket.external_id == alert["external_id"])
    ticket = db.scalar(same_alert)
    if ticket:
        return ticket, False
    try:
        owner = db.scalar(select(User).where(User.email == INTEGRATION_OWNER))
        if owner is None:
            owner = User(email=INTEGRATION_OWNER, role="User")
            db.add(owner)
            db.flush()
        ticket = create_ticket(db, owner.id, alert["subject"], alert["description"], alert["source"], alert["external_id"])
        return ticket, True
    except IntegrityError:
        db.rollback()
        ticket = db.scalar(same_alert)
        if ticket is None:
            raise  # Not a duplicate alert: let the queue retry.
        return ticket, False
