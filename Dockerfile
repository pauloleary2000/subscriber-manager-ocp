FROM python:3.11-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    HOME=/app

WORKDIR /app

COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py xui_client.py init.sql ./
COPY templates ./templates

# Prepare /app and /app/tg_session for OpenShift arbitrary non-root UID (gid 0)
RUN mkdir -p /app/tg_session && \
    chgrp -R 0 /app && \
    chmod -R g=u /app

EXPOSE 5000

USER 1001

# Single worker: stable sessions (shared SECRET_KEY) + safer Telethon SQLite / in-memory caches.
CMD ["gunicorn", "--workers", "1", "--threads", "8", "--timeout", "120", "--bind", "0.0.0.0:5000", "app:app"]
