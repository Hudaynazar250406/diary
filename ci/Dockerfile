# Образ для проверок CI (линтеры, тесты, миграции). Это НЕ образ приложения:
# приложение собирается из Dockerfile в корне репозитория.
#
# Базовый образ закреплён digest'ом; зависимости ставятся из requirements.txt,
# который подключает requirements-prod.lock, поэтому в проверках используются
# ровно те версии, что попадут в поставляемый образ.
FROM python:3.13-slim@sha256:7249d5587b78209a006dc4a3b5340678f84ea729239193aa559962cd8c1fce50

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /app

# make нужен, чтобы CI вызывал те же цели, что и локальная разработка.
RUN apt-get update \
    && apt-get install --yes --no-install-recommends make \
    && rm -rf /var/lib/apt/lists/*

COPY requirements.txt requirements-prod.lock ./
RUN pip install --no-cache-dir -r requirements.txt

# Проверки не должны выполняться от root. Домашний каталог нужен инструментам,
# которые пишут кэш в $HOME (например, pip-audit).
RUN groupadd --system --gid 1000 ci \
    && useradd --system --uid 1000 --gid ci --create-home ci

# Каталог /app должен быть доступен пользователю ci на запись: ruff, pytest
# и coverage создают рядом с кодом кэш и файлы отчётов.
RUN chown ci:ci /app

COPY --chown=ci:ci . .

USER ci
