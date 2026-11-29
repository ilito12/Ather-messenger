# syntax=docker/dockerfile:1
# Единый образ для обоих ботов: aiogram 3 + httpx + psutil.
FROM python:3.12-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1 \
    TZ=Europe/Moscow

WORKDIR /app

# curl нужен build_and_notify.sh, docker-cli — команде /status.
RUN apt-get update \
 && apt-get install -y --no-install-recommends curl ca-certificates \
 && rm -rf /var/lib/apt/lists/*

COPY aiogram/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

# Код обоих ботов и общие модули.
COPY bot.py /app/bot.py
COPY user_bot.py /app/user_bot.py
COPY requirements.txt /app/requirements.txt
COPY build_and_notify.sh /app/build_and_notify.sh
COPY aiogram/ /app/aiogram/

RUN mkdir -p /app/backups /app/apk /app/releases

CMD ["python", "aiogram/server_bot.py"]
