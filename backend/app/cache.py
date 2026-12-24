"""Cache-aside for the ticket list. Without REDIS_URL, every read goes to the database."""
import json
import logging
import os

import redis

REDIS_URL = os.getenv("REDIS_URL")
TTL_SECONDS = int(os.getenv("CACHE_TTL_SECONDS", "30"))

logger = logging.getLogger("uvicorn.error")

# Short timeouts: a slow cache must not be slower than the database it protects.
client = redis.Redis.from_url(REDIS_URL, socket_timeout=1, socket_connect_timeout=1, decode_responses=True) if REDIS_URL else None


def key(role, user_id):
    # One entry per scope: IT sees every ticket, a User only their own. Never share an entry between users.
    return "tickets:it" if role == "IT" else f"tickets:user:{user_id}"


def get(user):
    """The cached list, or None on a miss. A cache failure is a miss, not an error."""
    if not client:
        return None
    try:
        value = client.get(key(user.role, user.id))
    except redis.RedisError:
        logger.warning("Cache unavailable; reading from the database")
        return None
    return json.loads(value) if value else None


def put(user, tickets):
    if not client:
        return
    try:
        client.setex(key(user.role, user.id), TTL_SECONDS, json.dumps(tickets))
    except redis.RedisError:
        pass


def invalidate(ticket):
    """Call after commit. If this fails, the stale list lives until its TTL ends.

    ponytail: a read that started before the commit can store the old list after this delete;
    the TTL bounds that too. Version the keys if stale reads ever matter.
    """
    if not client:
        return
    try:
        client.delete(key("IT", None), key("User", ticket.user_id))
    except redis.RedisError:
        logger.warning("Could not invalidate the cache for ticket %s", ticket.id)
