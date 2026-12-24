"""The pieces the full monolith adds: cache, worker and cron command."""
import unittest
from datetime import timedelta
from unittest.mock import patch

import redis
from fastapi.testclient import TestClient

from app import cache, notifications, reminders, worker
from app.auth import hash_password
from app.database import Base, SentEvent, Session, Ticket, User, engine, now
from app.main import app


class FakeRedis:
    def __init__(self):
        self.data = {}
        self.down = False

    def check(self):
        if self.down:
            raise redis.ConnectionError("down")

    def get(self, key):
        self.check()
        return self.data.get(key)

    def setex(self, key, ttl, value):
        self.check()
        self.data[key] = value

    def delete(self, *keys):
        self.check()
        for key in keys:
            self.data.pop(key, None)


class CacheTests(unittest.TestCase):
    def setUp(self):
        self.redis = FakeRedis()
        change = patch.object(cache, "client", self.redis)
        change.start()
        self.addCleanup(change.stop)
        self.client = TestClient(app)
        self.client.__enter__()
        self.addCleanup(self.client.__exit__, None, None, None)
        with Session() as db:
            if not db.query(User).filter_by(email="cache@example.com").first():
                db.add(User(email="cache@example.com", role="User", password_hash=hash_password("cache-test-password")))
                db.commit()
        self.user = self.login("user@example.com", "student-test-password")
        self.other = self.login("cache@example.com", "cache-test-password")
        self.it = self.login("it@example.com", "it-test-password")

    def login(self, email, password):
        token = self.client.post("/api/login", json={"email": email, "password": password}).json()["token"]
        return {"Authorization": "Bearer " + token}

    def tickets(self, headers):
        response = self.client.get("/api/tickets", headers=headers)
        return response.headers["X-App-Cache"], [t["id"] for t in response.json()]

    def test_cache_aside(self):
        new = self.client.post("/api/tickets", headers=self.user, json={"subject": "VPN", "description": "x"}).json()["id"]
        self.assertEqual(self.tickets(self.user)[0], "miss")
        state, ids = self.tickets(self.user)
        self.assertEqual(state, "hit")
        self.assertIn(new, ids)
        # Each scope has its own entry: another user never reads this one.
        state, ids = self.tickets(self.other)
        self.assertEqual((state, ids), ("miss", []))
        self.assertEqual(self.tickets(self.it)[0], "miss")
        self.assertEqual(self.tickets(self.it)[0], "hit")

        # A change invalidates the owner's list and IT's, after the commit.
        self.client.patch(f"/api/tickets/{new}", headers=self.it, json={"status": "resolved", "priority": "high"})
        self.assertEqual(self.tickets(self.user)[0], "miss")
        self.assertEqual(self.tickets(self.it)[0], "miss")
        self.assertEqual(self.tickets(self.other)[0], "hit")

    def test_cache_down_falls_back_to_the_database(self):
        self.redis.down = True
        with self.assertLogs("uvicorn.error"):
            response = self.client.post("/api/tickets", headers=self.user, json={"subject": "VPN", "description": "x"})
            self.assertEqual(response.status_code, 201)
            self.assertIn(response.json()["id"], self.tickets(self.user)[1])


class WorkerTests(unittest.TestCase):
    def setUp(self):
        Base.metadata.create_all(engine)
        self.sent = []
        with Session() as db:
            user = db.query(User).first() or User(email="worker@example.com", role="User")
            db.add(user)
            db.flush()
            self.open = Ticket(subject="a", description="x", user_id=user.id, due_at=now() - timedelta(minutes=1))
            self.resolved = Ticket(subject="b", description="x", user_id=user.id, due_at=now() - timedelta(minutes=1), status="resolved")
            self.future = Ticket(subject="c", description="x", user_id=user.id, due_at=now() + timedelta(days=1))
            db.add_all([self.open, self.resolved, self.future])
            db.commit()
            self.ids = self.open.id, self.resolved.id, self.future.id

    def send(self, recipient, subject, body):
        self.sent.append((recipient, subject))

    def handle(self, kind, ticket_id, db=True):
        message = {"type": kind, "event_id": f"{kind}:{ticket_id}", "ticket_id": ticket_id, "recipient": "me@example.com"}
        if not db:
            return worker.handle(message, self.send)
        with Session() as session:
            return worker.handle(message, self.send, session)

    def test_duplicate_event_is_sent_once(self):
        open_id = self.ids[0]
        self.assertTrue(self.handle("ticket_created", open_id))
        self.assertFalse(self.handle("ticket_created", open_id))
        self.assertTrue(self.handle("ticket_due", open_id))
        self.assertEqual(len(self.sent), 2)

    def test_reminder_of_a_resolved_ticket_is_discarded(self):
        self.assertFalse(self.handle("ticket_due", self.ids[1]))
        self.assertFalse(self.handle("ticket_due", 999_999))
        self.assertEqual(self.sent, [])

    def test_without_database_every_message_is_sent(self):
        self.assertTrue(self.handle("ticket_due", self.ids[1], db=False))
        self.assertTrue(self.handle("ticket_due", self.ids[1], db=False))

    def test_bad_messages_and_send_failures_raise(self):
        with self.assertRaises(KeyError):
            self.handle("unknown", self.ids[0])

        def broken(*_):
            raise OSError("smtp down")

        self.send = broken
        with self.assertRaises(OSError):
            self.handle("ticket_created", self.ids[2])
        with Session() as db:  # Not recorded, so the retry sends it.
            self.assertIsNone(db.get(SentEvent, f"ticket_created:{self.ids[2]}"))

    def test_cron_queues_each_due_ticket_once(self):
        queued = []
        with patch.object(notifications, "publish", lambda kind, ticket: queued.append((kind, ticket.id)) or True):
            first = reminders.run()
            self.assertEqual(reminders.run(), 0)
        self.assertGreaterEqual(first, 1)
        ids = [ticket_id for _, ticket_id in queued]
        self.assertIn(self.ids[0], ids)
        self.assertNotIn(self.ids[1], ids)
        self.assertNotIn(self.ids[2], ids)

    def test_cron_retries_when_the_queue_fails(self):
        def broken(kind, ticket):
            raise OSError("queue down")

        with patch.object(notifications, "publish", broken), self.assertLogs("reminders"):
            self.assertEqual(reminders.run(), 0)
        with Session() as db:
            self.assertIsNone(db.get(Ticket, self.ids[0]).reminded_at)
