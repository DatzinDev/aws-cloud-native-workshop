import hashlib
import hmac
import os
from datetime import datetime, timedelta, timezone

import jwt
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.orm import Session

from .database import User, get_db

bearer = HTTPBearer(auto_error=False)


def secret():
    value = os.environ.get("JWT_SECRET", "")
    if len(value) < 32:
        raise RuntimeError("JWT_SECRET must contain at least 32 characters")
    return value


# Local demo authentication. Session 3 replaces it with Cognito.
def hash_password(password: str):
    salt = os.urandom(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, 600_000)
    return f"{salt.hex()}:{digest.hex()}"


def check_password(password, stored):
    if not stored:
        return False
    salt, expected = stored.split(":")
    digest = hashlib.pbkdf2_hmac("sha256", password.encode(), bytes.fromhex(salt), 600_000)
    return hmac.compare_digest(digest.hex(), expected)


def create_token(user):
    return jwt.encode(
        {"sub": str(user.id), "exp": datetime.now(timezone.utc) + timedelta(hours=2)},
        secret(),
        algorithm="HS256",
    )


def get_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    db: Session = Depends(get_db),
):
    try:
        token = jwt.decode(credentials.credentials, secret(), algorithms=["HS256"], options={"require": ["exp", "sub"]})
        user = db.get(User, int(token["sub"]))
        if user:
            return user
    except (AttributeError, jwt.InvalidTokenError, ValueError):
        pass
    raise HTTPException(401, "Inicia sesión para continuar", headers={"WWW-Authenticate": "Bearer"})


def seed_users(db):
    for email, role, variable in [
        ("user@example.com", "User", "DEMO_USER_PASSWORD"),
        ("it@example.com", "IT", "DEMO_IT_PASSWORD"),
    ]:
        if not db.scalar(select(User).where(User.email == email)):
            password = os.environ.get(variable, "")
            if len(password) < 8:
                raise RuntimeError(f"Define {variable} with at least 8 characters")
            db.add(User(email=email, role=role, password_hash=hash_password(password)))
    db.commit()
