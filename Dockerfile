FROM python:3.13-slim@sha256:7249d5587b78209a006dc4a3b5340678f84ea729239193aa559962cd8c1fce50

# Отключаем буферизацию stdout/stderr и создание .pyc
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PIP_DISABLE_PIP_VERSION_CHECK=1

# Идентификатор коммита запекается в образ на сборке: /version сообщает его
# без захардкоженной строки. При локальной сборке без аргумента — "unknown".
ARG COMMIT_SHA=unknown
ENV COMMIT_SHA=${COMMIT_SHA}

WORKDIR /app

# Обновление пакетов базового Debian: часть пакетов содержит уязвимости HIGH,
# для которых уже есть исправления в репозитории.
RUN apt-get update \
    && apt-get upgrade --yes \
    && rm -rf /var/lib/apt/lists/*

# pip и setuptools поставляются с базовым образом и содержат известные
# уязвимости уровня HIGH (в том числе в собственных копиях urllib3 и msgpack).
# Обновление убирает их из поставляемого образа.
RUN python -m pip install --no-cache-dir --upgrade pip setuptools

# psycopg[binary] не требует gcc/libpq-dev — образ меньше
COPY requirements-prod.lock .
RUN pip install --no-cache-dir -r requirements-prod.lock

# Отдельный непривилегированный пользователь
RUN groupadd --system --gid 1000 app \
    && useradd --system --uid 1000 --gid app --no-create-home app

COPY --chown=app:app . .

USER app

EXPOSE 5000

# Gunicorn: 2 воркера, bind на все интерфейсы, лог в stdout
CMD ["gunicorn", "--workers", "2", "--bind", "0.0.0.0:5000", "--access-logfile", "-", "--error-logfile", "-", "run:app"]

#Слой — это набор изменений в файловой системе, который создаётся при выполнении инструкции Dockerfile.

# RUN apt-get install python — создаёт файлы → слой = эти файлы

# RUN pip install flask — создаёт файлы → слой = эти файлы

# ENV PATH=/usr/bin — ничего не создаёт → слоя нет

# CMD ["gunicorn"] — ничего не создаёт → слоя нет

# USER app — ничего не создаёт → слоя нет

# WORKDIR /app — создаёт папку → слой = эта папка (8 KB)

# COPY . . — копирует файлы → слой = скопированные файлы
