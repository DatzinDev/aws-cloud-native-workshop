import os
from contextlib import asynccontextmanager
from datetime import timedelta, timezone
from pathlib import Path
from typing import Literal
from uuid import uuid4

from fastapi import Depends, FastAPI, File, HTTPException, UploadFile
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field, ConfigDict
from sqlalchemy import select
from sqlalchemy.orm import Session

from . import auth, notifications
from .auth import check_password, create_token, get_user, secret, seed_users
from .database import Attachment, Base, Comment, Session as DBSession, Ticket, User, engine, get_db, now
from .storage import delete_file, download_response, save_file

MAX_FILE_SIZE = 10 * 1024 * 1024
TICKET_DUE_MINUTES = int(os.getenv("TICKET_DUE_MINUTES", "1440"))


@asynccontextmanager
async def lifespan(app):
    Base.metadata.create_all(engine)
    if not auth.COGNITO_ISSUER:
        secret()
        with DBSession() as db:
            seed_users(db)
    yield


app = FastAPI(title="IT Tickets", lifespan=lifespan)


class Input(BaseModel):
    model_config = ConfigDict(str_strip_whitespace=True)


class Login(Input):
    email: str = Field(max_length=254)
    password: str = Field(min_length=1, max_length=200)


class TicketInput(Input):
    subject: str = Field(min_length=1, max_length=120)
    description: str = Field(min_length=1, max_length=4000)


class TicketUpdate(Input):
    status: Literal["open", "in_progress", "resolved"]
    priority: Literal["low", "normal", "high"]


class CommentInput(Input):
    body: str = Field(min_length=1, max_length=2000)


def iso(value):
    return value.replace(tzinfo=timezone.utc).isoformat()


def user_data(user):
    return {"id": user.id, "email": user.email, "role": user.role}


def ticket_data(ticket):
    return {
        "id": ticket.id,
        "subject": ticket.subject,
        "description": ticket.description,
        "status": ticket.status,
        "priority": ticket.priority,
        "user_id": ticket.user_id,
        "created_at": iso(ticket.created_at),
        "due_at": iso(ticket.due_at),
    }


def accessible_ticket(ticket_id, user, db):
    ticket = db.get(Ticket, ticket_id)
    if not ticket or (user.role != "IT" and ticket.user_id != user.id):
        raise HTTPException(404, "Ticket no encontrado")
    return ticket


@app.get("/api/health")
def health():
    return {"status": "ok"}


@app.get("/api/config")
def config():
    """Public settings: tells the frontend which login to use."""
    if not auth.COGNITO_ISSUER:
        return {"cognito": None}
    return {"cognito": {"domain": auth.COGNITO_DOMAIN, "client_id": auth.COGNITO_CLIENT_ID}}


@app.post("/api/login")
def login(data: Login, db: Session = Depends(get_db)):
    if auth.COGNITO_ISSUER:
        raise HTTPException(404, "Usa el inicio de sesión de Cognito")
    user = db.scalar(select(User).where(User.email == data.email.lower()))
    if not user or not check_password(data.password, user.password_hash):
        raise HTTPException(401, "Credenciales incorrectas")
    return {"token": create_token(user), "user": user_data(user)}


@app.get("/api/me")
def me(user: User = Depends(get_user)):
    return user_data(user)


@app.get("/api/tickets")
def list_tickets(user: User = Depends(get_user), db: Session = Depends(get_db)):
    query = select(Ticket).order_by(Ticket.id.desc())
    if user.role != "IT":
        query = query.where(Ticket.user_id == user.id)
    return [ticket_data(t) for t in db.scalars(query)]


@app.post("/api/tickets", status_code=201)
def create_ticket(data: TicketInput, user: User = Depends(get_user), db: Session = Depends(get_db)):
    if user.role != "User":
        raise HTTPException(403, "Solo User puede crear solicitudes")
    ticket = Ticket(**data.model_dump(), user_id=user.id, due_at=now() + timedelta(minutes=TICKET_DUE_MINUTES))
    db.add(ticket)
    db.commit()
    db.refresh(ticket)
    notifications.ticket_created(ticket)
    return ticket_data(ticket)


@app.get("/api/tickets/{ticket_id}")
def detail(ticket_id: int, user: User = Depends(get_user), db: Session = Depends(get_db)):
    ticket = accessible_ticket(ticket_id, user, db)
    comments = db.scalars(select(Comment).where(Comment.ticket_id == ticket_id).order_by(Comment.id))
    files = db.scalars(select(Attachment).where(Attachment.ticket_id == ticket_id).order_by(Attachment.id))
    return {
        **ticket_data(ticket),
        "comments": [
            {"id": c.id, "body": c.body, "author": db.get(User, c.author_id).email, "created_at": iso(c.created_at)}
            for c in comments
        ],
        "attachments": [{"id": f.id, "filename": f.filename, "size": f.size} for f in files],
    }


@app.patch("/api/tickets/{ticket_id}")
def update_ticket(ticket_id: int, data: TicketUpdate, user: User = Depends(get_user), db: Session = Depends(get_db)):
    if user.role != "IT":
        raise HTTPException(403, "Solo IT puede cambiar el estado y la prioridad")
    ticket = accessible_ticket(ticket_id, user, db)
    ticket.status = data.status
    ticket.priority = data.priority
    db.commit()
    if ticket.status == "resolved":
        notifications.ticket_resolved(ticket)
    return ticket_data(ticket)


@app.post("/api/tickets/{ticket_id}/comments", status_code=201)
def add_comment(ticket_id: int, data: CommentInput, user: User = Depends(get_user), db: Session = Depends(get_db)):
    accessible_ticket(ticket_id, user, db)
    db.add(Comment(ticket_id=ticket_id, author_id=user.id, body=data.body))
    db.commit()
    return {"status": "created"}


@app.post("/api/tickets/{ticket_id}/attachments", status_code=201)
def add_attachment(ticket_id: int, file: UploadFile = File(...), user: User = Depends(get_user), db: Session = Depends(get_db)):
    accessible_ticket(ticket_id, user, db)
    name = Path((file.filename or "archivo").replace("\\", "/")).name[:255]
    contents = file.file.read(MAX_FILE_SIZE + 1)
    if len(contents) > MAX_FILE_SIZE:
        raise HTTPException(413, "El archivo supera 10 MB")
    if not contents:
        raise HTTPException(400, "El archivo está vacío")
    key = uuid4().hex
    save_file(key, contents)
    try:
        db.add(Attachment(ticket_id=ticket_id, filename=name or "archivo", storage_key=key, size=len(contents)))
        db.commit()
    except Exception:
        delete_file(key)
        raise
    return {"status": "created"}


@app.get("/api/tickets/{ticket_id}/attachments/{attachment_id}")
def download(ticket_id: int, attachment_id: int, user: User = Depends(get_user), db: Session = Depends(get_db)):
    accessible_ticket(ticket_id, user, db)
    attachment = db.get(Attachment, attachment_id)
    if not attachment or attachment.ticket_id != ticket_id:
        raise HTTPException(404, "Archivo no encontrado")
    response = download_response(attachment.storage_key, attachment.filename)
    if response is None:
        raise HTTPException(404, "Archivo no encontrado")
    return response


# The compiled frontend and API are served by one process in the initial monolith.
static = Path(__file__).resolve().parents[1] / "static"
if static.is_dir():
    app.mount("/", StaticFiles(directory=static, html=True), name="frontend")
