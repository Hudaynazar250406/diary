"""Наблюдаемость приложения: структурированные журналы и метрики Prometheus.

Модуль закрывает требования 1–4 ЛР8:

1. журналы структурированные — одна JSON-строка на событие;
2. в каждой записи есть время, уровень, тип события, адрес операции,
   результат и идентификатор запроса;
3. пароли, токены и прочие секреты в журналы не попадают;
4. метрики: запросы, ошибки, время ответа, состояние приложения
   и предметная метрика.

Ключевое решение — редактирование секретов делается на уровне форматтера,
а не на уровне вызывающего кода. Разработчик не может «забыть» замаскировать
пароль: любой атрибут с именем из ``SECRET_KEYS`` вырезается до сериализации,
а значения внутри ``request.form``/``request.headers`` проходят через
``redact_mapping``. Это защита «по умолчанию», а не по договорённости.
"""

from __future__ import annotations

import json
import logging
import re
import time
import uuid
from typing import Any

from flask import Flask, Response, g, request
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    CollectorRegistry,
    Counter,
    Gauge,
    Histogram,
    generate_latest,
)
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from app.extensions import db

REQUEST_ID_HEADER = "X-Request-ID"

#: Имена атрибутов и полей, значение которых никогда не попадает в журнал.
#: Сравнение идёт по подстроке в нижнем регистре, поэтому ``password_confirm``,
#: ``X-Api-Token`` и ``access_token`` попадают сюда автоматически.
SECRET_KEYS = (
    "password",
    "passwd",
    "secret",
    "token",
    "authorization",
    "api_key",
    "apikey",
    "cookie",
    "session",
    "csrf",
    "private_key",
    "credit_card",
)

MASK = "***REDACTED***"

#: Значения, похожие на учётные данные, вырезаются даже из свободного текста
#: (например, из текста исключения, куда мог попасть DSN с паролем).
_SECRET_IN_TEXT = re.compile(
    r"(?P<key>password|passwd|secret|token|api[_-]?key|authorization)"
    r"(?P<sep>\s*[=:]\s*)"
    r"(?P<value>[^\s,;&'\"]+)",
    re.IGNORECASE,
)


def _is_secret_key(name: str) -> bool:
    """Является ли имя атрибута потенциальным носителем секрета."""
    lowered = name.lower()
    return any(marker in lowered for marker in SECRET_KEYS)


def redact_mapping(data: Any) -> Any:
    """Рекурсивно маскировать секреты в словарях, списках и строках.

    Функция не мутирует входные данные: форма запроса остаётся рабочей,
    маскируется только копия, уходящая в журнал.
    """
    if isinstance(data, dict):
        return {key: (MASK if _is_secret_key(str(key)) else redact_mapping(value)) for key, value in data.items()}
    if isinstance(data, (list, tuple)):
        return [redact_mapping(item) for item in data]
    if isinstance(data, str):
        return redact_text(data)
    return data


def redact_text(text_value: str) -> str:
    """Вырезать из строки конструкции вида ``password=...``."""
    return _SECRET_IN_TEXT.sub(
        lambda match: f"{match.group('key')}{match.group('sep')}{MASK}",
        text_value,
    )


class JsonFormatter(logging.Formatter):
    """Одна строка JSON на событие — формат, который читают и человек, и Loki."""

    def format(self, record: logging.LogRecord) -> str:
        payload: dict[str, Any] = {
            "timestamp": self.formatTime(record, "%Y-%m-%dT%H:%M:%S%z"),
            "level": record.levelname,
            "logger": record.name,
            "event": getattr(record, "event", record.name),
            "request_id": getattr(record, "request_id", None),
            "method": getattr(record, "method", None),
            "path": getattr(record, "path", None),
            "status": getattr(record, "status", None),
            "duration_ms": getattr(record, "duration_ms", None),
            "message": redact_text(record.getMessage()),
        }
        details = getattr(record, "details", None)
        if details:
            payload["details"] = redact_mapping(details)
        if record.exc_info:
            # Текст исключения тоже может содержать DSN с паролем.
            payload["exception"] = redact_text(self.formatException(record.exc_info))
        return json.dumps(payload, ensure_ascii=False, separators=(",", ":"))


class PrometheusMetrics:
    """Метрики приложения в отдельном реестре.

    Отдельный ``CollectorRegistry`` (а не глобальный) нужен, чтобы тесты
    и повторная инициализация не падали с «Duplicated timeseries».
    """

    def __init__(self, registry: CollectorRegistry | None = None) -> None:
        self.registry = registry or CollectorRegistry()
        self.requests = Counter(
            "studenttrack_requests_total",
            "Всего HTTP-запросов.",
            labelnames=("method", "endpoint", "status"),
            registry=self.registry,
        )
        self.errors = Counter(
            "studenttrack_request_errors_total",
            "HTTP-ответы с кодом 5xx (ошибки сервера).",
            labelnames=("method", "endpoint", "status"),
            registry=self.registry,
        )
        self.duration = Histogram(
            "studenttrack_request_duration_seconds",
            "Время ответа HTTP-запроса.",
            labelnames=("method", "endpoint"),
            buckets=(0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0),
            registry=self.registry,
        )
        self.app_up = Gauge(
            "studenttrack_app_up",
            "1 — процесс приложения отвечает, 0 — нет.",
            registry=self.registry,
        )
        self.db_up = Gauge(
            "studenttrack_db_up",
            "1 — база отвечает на SELECT 1, 0 — недоступна.",
            registry=self.registry,
        )
        # Предметная метрика: сколько сущностей реально живёт в системе.
        # Именно её отсутствие в прототипе было справедливо раскритиковано:
        # счётчик запросов есть у любого HTTP-сервера, а бизнес-объём — нет.
        self.students = Gauge(
            "studenttrack_students_total",
            "Количество студентов в базе.",
            registry=self.registry,
        )
        self.grades = Gauge(
            "studenttrack_grades_total",
            "Количество выставленных оценок.",
            registry=self.registry,
        )

    def observe(self, method: str, endpoint: str, status: int, seconds: float) -> None:
        """Учесть один завершённый запрос.

        В ``studenttrack_request_errors_total`` попадают только 5xx.

        Почему не 4xx: 404 и 401 — это не отказ сервиса, а поведение клиента
        (сканеры, устаревшие ссылки, неверный токен). Если считать их
        ошибками, то доля «ошибок» на публичном стенде растёт от одного
        сканера, и алерт StudentTrackHighErrorRate начинает срабатывать
        без всякого инцидента. Клиентские ошибки при этом не теряются:
        они видны в ``studenttrack_requests_total`` через метку ``status``.
        """
        status_label = str(status)
        self.requests.labels(method=method, endpoint=endpoint, status=status_label).inc()
        if status >= 500:
            self.errors.labels(method=method, endpoint=endpoint, status=status_label).inc()
        self.duration.labels(method=method, endpoint=endpoint).observe(seconds)


def event_logger(name: str) -> logging.Logger:
    logger = logging.getLogger(name)
    logger.setLevel(logging.INFO)
    logger.propagate = False
    if not any(getattr(handler, "_studenttrack_json", False) for handler in logger.handlers):
        handler = logging.StreamHandler()
        handler.setFormatter(JsonFormatter())
        handler._studenttrack_json = True  # type: ignore[attr-defined]
        logger.addHandler(handler)
    return logger


def log_event(logger: logging.Logger, event: str, level: int = logging.INFO, **details: Any) -> None:
    """Записать структурированное событие приложения.

    Поля ``method``/``path``/``status``/``request_id`` подставляются из
    текущего запроса, если он есть; в фоновых задачах они остаются ``None``.

    Логгер принудительно включается: ``logger.disabled`` может выставить
    тестовая обвязка или сторонний код, и тогда события исчезают молча —
    худший вид отказа журналирования, потому что «всё же работало».
    """
    if logger.disabled:
        logger.disabled = False
    extra: dict[str, Any] = {
        "event": event,
        "details": details or None,
        "request_id": g.get("request_id"),
        "method": g.get("request_method"),
        "path": g.get("request_path"),
        "status": g.get("request_status"),
        "duration_ms": g.get("request_duration_ms"),
    }
    logger.log(level, event, extra=extra)


def _refresh_domain_metrics(metrics: PrometheusMetrics) -> None:
    """Обновить состояние и предметные метрики.

    Вызывается только из ``/metrics``: считать ``COUNT(*)`` на каждый
    HTTP-запрос — это лишняя нагрузка на базу, а сбор метрик и так идёт
    раз в 15 секунд по расписанию Prometheus.
    """
    metrics.app_up.set(1)
    try:
        db.session.execute(text("SELECT 1"))
        metrics.db_up.set(1)
    except SQLAlchemyError:
        db.session.rollback()
        metrics.db_up.set(0)

    # Отдельный try: база может отвечать, но таблиц ещё нет (миграции не применены).
    try:
        from app.models.grade import Grade
        from app.models.student import Student

        metrics.students.set(db.session.query(Student.id).count())
        metrics.grades.set(db.session.query(Grade.id).count())
    except SQLAlchemyError:
        db.session.rollback()


def init_observability(app: Flask, metrics: PrometheusMetrics | None = None) -> PrometheusMetrics:
    """Подключить журналы, идентификатор запроса и эндпоинт ``/metrics``."""
    metrics = metrics or PrometheusMetrics()
    app.extensions["metrics"] = metrics
    access_logger = event_logger("studenttrack.access")
    app.extensions["access_logger"] = access_logger

    # Уровень журналирования из окружения: LOG_LEVEL=DEBUG на стенде,
    # INFO по умолчанию. Уровень самого gunicorn задаётся отдельно.
    app.logger.setLevel(logging.INFO)

    @app.before_request
    def _start_request() -> None:
        # Входящий X-Request-ID принимается, чтобы проследить запрос через
        # nginx и два экземпляра приложения; иначе генерируется новый.
        g.request_id = request.headers.get(REQUEST_ID_HEADER) or uuid.uuid4().hex
        g.request_started = time.perf_counter()
        g.request_method = request.method
        g.request_path = request.path

    @app.after_request
    def _finish_request(response: Response) -> Response:
        started = getattr(g, "request_started", None)
        elapsed = time.perf_counter() - started if started else 0.0
        g.request_status = response.status_code
        g.request_duration_ms = round(elapsed * 1000, 2)

        endpoint = request.endpoint or "unmatched"
        # Сам /metrics не учитывается: иначе скрейп Prometheus раздувает
        # счётчик запросов и искажает картину нагрузки.
        if request.path != "/metrics":
            metrics.observe(request.method, endpoint, response.status_code, elapsed)

        level = logging.ERROR if response.status_code >= 500 else logging.INFO
        log_event(
            access_logger,
            "http_request",
            level=level,
            endpoint=endpoint,
            query=dict(request.args) if request.args else None,
        )
        response.headers[REQUEST_ID_HEADER] = g.request_id
        return response

    @app.route("/metrics")
    def prometheus_metrics() -> Response:
        """Метрики в текстовом формате Prometheus."""
        _refresh_domain_metrics(metrics)
        return Response(generate_latest(metrics.registry), mimetype=CONTENT_TYPE_LATEST)

    return metrics


def register_secret_safe_logging(app: Flask) -> None:
    """Защитить журнал исключений Flask от попадания секретов.

    ``app.logger`` используется для 500-х ошибок. Без своего обработчика
    Flask пишет traceback в stderr в свободной форме — его неудобно парсить,
    а DSN с паролем из текста исключения попадёт в журнал как есть.
    """
    handler = logging.StreamHandler()
    handler.setFormatter(JsonFormatter())
    handler._studenttrack_json = True  # type: ignore[attr-defined]
    app.logger.handlers = [handler]
    app.logger.propagate = False
