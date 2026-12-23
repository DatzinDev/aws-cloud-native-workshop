import json
import os
from datetime import datetime, timezone

import boto3
from sqlalchemy import ForeignKey, String, Text, create_engine
from sqlalchemy.engine import URL
from sqlalchemy.orm import DeclarativeBase, Mapped, mapped_column, sessionmaker


def now():
    return datetime.now(timezone.utc).replace(tzinfo=None)


def db_credentials():
    secret_arn = os.getenv("DB_SECRET_ARN")
    if not secret_arn:
        return os.getenv("DB_USER", "tickets"), os.getenv("DB_PASSWORD")
    response = boto3.client("secretsmanager").get_secret_value(SecretId=secret_arn)
    value = json.loads(response["SecretString"])
    return value["username"], value["password"]


def build_url():
    username, password = db_credentials()
    return URL.create(
        "postgresql+psycopg",
        username=username,
        password=password,
        host=os.getenv("DB_HOST", "localhost"),
        database=os.getenv("DB_NAME", "tickets"),
    )


database_url = os.getenv("DATABASE_URL") or build_url()
engine = create_engine(database_url, pool_pre_ping=True)
Session = sessionmaker(bind=engine)


class Base(DeclarativeBase):
    pass


class User(Base):
    __tablename__ = "users"

    id: Mapped[int] = mapped_column(primary_key=True)
    email: Mapped[str] = mapped_column(String(254), unique=True)
    password_hash: Mapped[str | None] = mapped_column(String(200))
    # Used from session 3 on: Cognito users have a sub and no local password.
    cognito_sub: Mapped[str | None] = mapped_column(String(64), unique=True)
    role: Mapped[str] = mapped_column(String(10))


class Ticket(Base):
    __tablename__ = "tickets"

    id: Mapped[int] = mapped_column(primary_key=True)
    subject: Mapped[str] = mapped_column(String(120))
    description: Mapped[str] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(20), default="open")
    priority: Mapped[str] = mapped_column(String(10), default="normal")
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id"), index=True)
    created_at: Mapped[datetime] = mapped_column(default=now)
    due_at: Mapped[datetime]


class Comment(Base):
    __tablename__ = "comments"

    id: Mapped[int] = mapped_column(primary_key=True)
    ticket_id: Mapped[int] = mapped_column(ForeignKey("tickets.id"), index=True)
    author_id: Mapped[int] = mapped_column(ForeignKey("users.id"))
    body: Mapped[str] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(default=now)


class Attachment(Base):
    __tablename__ = "attachments"

    id: Mapped[int] = mapped_column(primary_key=True)
    ticket_id: Mapped[int] = mapped_column(ForeignKey("tickets.id"), index=True)
    filename: Mapped[str] = mapped_column(String(255))
    storage_key: Mapped[str] = mapped_column(String(80), unique=True)
    size: Mapped[int]


def get_db():
    with Session() as db:
        yield db
