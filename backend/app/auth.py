import hashlib
import hmac
import json
import os
import urllib.request
from datetime import datetime, timedelta, timezone

import jwt
from fastapi import Depends, HTTPException
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.orm import Session

from .database import User, get_db

bearer = HTTPBearer(auto_error=False)

# With COGNITO_ISSUER, Cognito handles sign-in (session 3). Without it, the local demo login is used.
COGNITO_ISSUER = os.getenv("COGNITO_ISSUER")
COGNITO_CLIENT_ID = os.getenv("COGNITO_CLIENT_ID")
COGNITO_DOMAIN = os.getenv("COGNITO_DOMAIN")
jwks = jwt.PyJWKClient(f"{COGNITO_ISSUER}/.well-known/jwks.json", timeout=5) if COGNITO_ISSUER else None


def secret():
    value = os.environ.get("JWT_SECRET", "")
    if len(value) < 32:
        raise RuntimeError("JWT_SECRET must contain at least 32 characters")
    return value


# --- Local demo login ---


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


def local_user(token, db):
    claims = jwt.decode(token, secret(), algorithms=["HS256"], options={"require": ["exp", "sub"]})
    return db.get(User, int(claims["sub"]))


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


# --- Cognito ---


def cognito_claims(token):
    claims = jwt.decode(
        token,
        jwks.get_signing_key_from_jwt(token).key,
        algorithms=["RS256"],
        issuer=COGNITO_ISSUER,
        options={"require": ["exp", "iss", "sub"]},
    )
    # Access tokens carry client_id instead of aud. ID tokens must not open the API.
    if claims.get("token_use") != "access" or claims.get("client_id") != COGNITO_CLIENT_ID:
        raise jwt.InvalidTokenError("Not an access token for this app")
    return claims


def cognito_profile(token):
    """The access token has no email; Cognito returns it here."""
    request = urllib.request.Request(f"{COGNITO_DOMAIN}/oauth2/userInfo", headers={"Authorization": f"Bearer {token}"})
    with urllib.request.urlopen(request, timeout=5) as response:
        return json.load(response)


def cognito_user(token, db):
    claims = cognito_claims(token)
    groups = claims.get("cognito:groups", [])
    role = next((name for name in ("IT", "User") if name in groups), None)
    if role is None:
        raise HTTPException(403, "Tu usuario no pertenece al grupo User ni IT")

    user = db.scalar(select(User).where(User.cognito_sub == claims["sub"]))
    if user is None:
        # First sign-in. A verified email keeps the tickets created before Cognito.
        profile = cognito_profile(token)
        if not profile.get("email") or str(profile.get("email_verified")).lower() != "true":
            raise HTTPException(403, "Cognito no devolvió un correo verificado")
        email = profile["email"].lower()
        user = db.scalar(select(User).where(User.email == email)) or User(email=email)
        user.cognito_sub = claims["sub"]
        user.role = role
        db.add(user)
        db.commit()
    elif user.role != role:
        user.role = role
        db.commit()
    return user


# --- Used by every endpoint ---


def get_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(bearer),
    db: Session = Depends(get_db),
):
    user = None
    if credentials:
        try:
            user = (cognito_user if COGNITO_ISSUER else local_user)(credentials.credentials, db)
        except (jwt.PyJWKClientConnectionError, OSError):
            raise HTTPException(503, "No se pudo contactar con Cognito")
        except (jwt.PyJWTError, ValueError):
            pass
    if user is None:
        raise HTTPException(401, "Inicia sesión para continuar", headers={"WWW-Authenticate": "Bearer"})
    return user
