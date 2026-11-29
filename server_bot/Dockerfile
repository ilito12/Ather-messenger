FROM python:3.13-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PIP_NO_CACHE_DIR=1

# pg_dump/psql нужны для «Бэкап БД».
RUN apt-get update \
    && apt-get install -y --no-install-recommends postgresql-client ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY bot.py user_bot.py ./

RUN useradd --system --uid 10001 --home /app ather \
    && mkdir -p /app/backups /app/releases \
    && chown -R ather:ather /app

USER ather

# Переопределяется в docker-compose: python user_bot.py
CMD ["python", "bot.py"]
