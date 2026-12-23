import unittest
from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from unittest.mock import patch

import jwt
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient

from app import auth
from app.database import Base, Session, Ticket, User, engine, now
from app.main import app

KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
OTHER_KEY = rsa.generate_private_key(public_exponent=65537, key_size=2048)
ISSUER = "https://cognito.test/pool"


def token(sub, groups=("User",), key=KEY, minutes=5, **changes):
    claims = {
        "sub": sub, "iss": ISSUER, "client_id": "client", "token_use": "access", "cognito:groups": list(groups),
        "exp": datetime.now(timezone.utc) + timedelta(minutes=minutes), **changes,
    }
    return {"Authorization": "Bearer " + jwt.encode(claims, key, algorithm="RS256")}


class CognitoTests(unittest.TestCase):
    def setUp(self):
        Base.metadata.drop_all(engine)
        self.addCleanup(Base.metadata.drop_all, engine)
        self.profile = {"email": "user@example.com", "email_verified": "true"}
        signing_key = SimpleNamespace(key=KEY.public_key())
        for change in (
            patch.multiple(auth, COGNITO_ISSUER=ISSUER, COGNITO_CLIENT_ID="client", COGNITO_DOMAIN="https://login.test"),
            patch.object(auth, "jwks", SimpleNamespace(get_signing_key_from_jwt=lambda _: signing_key)),
            patch.object(auth, "cognito_profile", lambda _: self.profile),
        ):
            change.start()
            self.addCleanup(change.stop)
        self.client = TestClient(app)
        self.client.__enter__()
        self.addCleanup(self.client.__exit__, None, None, None)

    def me(self, headers):
        return self.client.get("/api/me", headers=headers)

    def test_valid_token(self):
        self.assertEqual(self.me(token("a")).json()["role"], "User")
        self.assertEqual(self.me(token("a", ["User", "IT"])).json()["role"], "IT")
        self.assertEqual(self.me(token("a")).json()["role"], "User")

    def test_rejected_tokens(self):
        for name, headers in {
            "signature": token("a", key=OTHER_KEY),
            "issuer": token("a", iss="https://cognito.test/other"),
            "client": token("a", client_id="other"),
            "id token": token("a", token_use="id"),
            "expired": token("a", minutes=-5),
            "garbage": {"Authorization": "Bearer abc"},
            "missing": {},
        }.items():
            with self.subTest(name):
                self.assertEqual(self.me(headers).status_code, 401)
        self.assertEqual(self.me(token("a", groups=[])).status_code, 403)

    def test_first_sign_in_keeps_previous_tickets(self):
        with Session() as db:
            user = User(email="user@example.com", role="User", password_hash="x")
            db.add(user)
            db.flush()
            db.add(Ticket(subject="VPN", description="x", user_id=user.id, due_at=now()))
            db.commit()
        for profile in ({"email_verified": "true"}, {"email": "user@example.com", "email_verified": "false"}):
            self.profile = profile
            self.assertEqual(self.me(token("a")).status_code, 403)
        self.profile = {"email": "user@example.com", "email_verified": "true"}
        self.assertEqual(len(self.client.get("/api/tickets", headers=token("a")).json()), 1)
        self.profile = {"email": "other@example.com", "email_verified": "true"}
        self.assertEqual(self.client.get("/api/tickets", headers=token("b")).json(), [])
        self.assertEqual(self.client.get("/api/tickets/1", headers=token("b")).status_code, 404)

    def test_local_login_is_disabled(self):
        response = self.client.post("/api/login", json={"email": "user@example.com", "password": "student-test-password"})
        self.assertEqual(response.status_code, 404)
        self.assertEqual(self.client.get("/api/config").json()["cognito"]["client_id"], "client")
