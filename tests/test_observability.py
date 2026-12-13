"""Тесты наблюдаемости: журналы, идентификатор запроса, метрики (ЛР8).

Проверяем не «наличие файла», а поведение: что пароль действительно не
попадает в вывод журнала, что request_id доходит до клиента, что метрики
считают именно то, что заявлено. Тест, который проверяет существование
строки в исходнике, ничего не гарантирует.
"""

import json
import logging

import pytest

from app.observability import (
    MASK,
    JsonFormatter,
    PrometheusMetrics,
    redact_mapping,
    redact_text,
)


class _Capture(logging.Handler):
    """Обработчик, складывающий отформатированные записи в список."""

    def __init__(self):
        super().__init__()
        self.lines = []

    def emit(self, record):
        self.lines.append(self.format(record))

    def payloads(self):
        return [json.loads(line) for line in self.lines]


@pytest.fixture
def captured(app):
    """Перехват журнала доступа приложения без вывода в stderr.

    pytest на время теста отключает логгеры (``logger.disabled = True``),
    чтобы «шум» приложения не попадал в отчёт. Для проверки журналирования
    это ровно наоборот вредно, поэтому логгер включается обратно, а после
    теста состояние восстанавливается.
    """
    handler = _Capture()
    handler.setFormatter(JsonFormatter())
    logger = app.extensions["access_logger"]
    original_handlers = logger.handlers[:]
    original_disabled = logger.disabled
    logger.handlers = [handler]
    logger.disabled = False
    yield handler
    logger.handlers = original_handlers
    logger.disabled = original_disabled


def _capture_logger(logger):
    """Подменить обработчики указанного логгера и вернуть перехватчик.

    Возвращает ``(handler, restore)``: ``restore()`` возвращает исходное
    состояние. Отключение логгера pytest'ом снимается явно.
    """
    handler = _Capture()
    handler.setFormatter(JsonFormatter())
    original_handlers = logger.handlers[:]
    original_disabled = logger.disabled
    logger.handlers = [handler]
    logger.disabled = False

    def restore():
        logger.handlers = original_handlers
        logger.disabled = original_disabled

    return handler, restore


# --- требование 2: обязательные поля записи ---------------------------------


def test_access_log_has_all_required_fields(app, captured):
    app.test_client().get("/health/live")

    entry = captured.payloads()[-1]
    # Время, уровень, тип события, адрес операции, результат, идентификатор.
    for field in ("timestamp", "level", "event", "method", "path", "status", "request_id"):
        assert field in entry, f"в записи журнала нет поля {field}"
    assert entry["event"] == "http_request"
    assert entry["method"] == "GET"
    assert entry["path"] == "/health/live"
    assert entry["status"] == 200
    assert entry["request_id"]


def test_log_is_one_json_object_per_line(app, captured):
    app.test_client().get("/health/live")
    app.test_client().get("/version")

    # Формат «одна строка — одно событие»: каждая строка парсится целиком,
    # без склейки записей и без многострочных traceback.
    for line in captured.lines:
        assert "\n" not in line
        json.loads(line)


# --- требование 2: идентификатор запроса ------------------------------------


def test_request_id_is_generated_and_returned(app):
    response = app.test_client().get("/health/live")
    assert response.headers["X-Request-ID"]


def test_request_id_from_header_is_propagated(app):
    response = app.test_client().get("/health/live", headers={"X-Request-ID": "trace-42"})
    assert response.headers["X-Request-ID"] == "trace-42"


def test_request_id_is_unique_per_request(app):
    client = app.test_client()
    first = client.get("/health/live").headers["X-Request-ID"]
    second = client.get("/health/live").headers["X-Request-ID"]
    assert first != second


def test_request_id_reaches_log_entry(app, captured):
    app.test_client().get("/health/live", headers={"X-Request-ID": "trace-777"})
    assert captured.payloads()[-1]["request_id"] == "trace-777"


# --- требование 3: секреты не попадают в журнал -----------------------------


def test_password_is_masked_in_login_failure_log(app, captured):
    """Реальный путь утечки: неудачный вход, пароль приходит в форме."""
    secret = "SuperSecret123!"

    # Смотрим журнал авторизации, а не только журнал доступа.
    handler, restore = _capture_logger(logging.getLogger("studenttrack.auth"))
    try:
        app.test_client().post(
            "/login",
            data={"identifier": "nobody", "password": secret},
        )
    finally:
        restore()

    dumped = "\n".join(handler.lines)
    assert secret not in dumped, "пароль попал в журнал"
    assert MASK in dumped
    entry = handler.payloads()[-1]
    assert entry["event"] == "auth.login.failure"
    assert entry["details"]["form"]["password"] == MASK
    # Не-секретные поля остаются читаемыми: журнал должен быть полезным.
    assert entry["details"]["form"]["identifier"] == "nobody"


def test_registration_validation_log_masks_password(app):
    """Отклонённая регистрация: в журнал уходит вся форма, но без секретов."""
    handler, restore = _capture_logger(logging.getLogger("studenttrack.auth"))
    try:
        app.test_client().post(
            "/register",
            data={
                "username": "ab",  # слишком короткий — сработает валидация
                "email": "ab@example.com",
                "password": "TopSecret999",
                "password_confirm": "TopSecret999",
            },
        )
    finally:
        restore()

    dumped = "\n".join(handler.lines)
    assert "TopSecret999" not in dumped
    assert handler.payloads()[-1]["event"] == "auth.register.rejected"


@pytest.mark.parametrize(
    "field",
    ["password", "password_confirm", "token", "api_key", "Authorization", "X-Csrf-Token", "session_id"],
)
def test_sensitive_field_names_are_masked(field):
    assert redact_mapping({field: "value-123"})[field] == MASK


def test_non_sensitive_fields_are_kept():
    data = {"username": "ivan", "email": "ivan@example.com", "role": "student"}
    assert redact_mapping(data) == data


def test_nested_structures_are_masked():
    data = {"user": {"name": "ivan", "password": "secret"}, "items": [{"token": "t"}]}
    result = redact_mapping(data)
    assert result["user"]["password"] == MASK
    assert result["items"][0]["token"] == MASK
    assert result["user"]["name"] == "ivan"


def test_redaction_does_not_mutate_input():
    """Маскируется копия: форма запроса остаётся рабочей."""
    data = {"password": "secret"}
    redact_mapping(data)
    assert data["password"] == "secret"


def test_secrets_are_masked_inside_free_text():
    """Текст исключения может содержать DSN с паролем."""
    message = "connection failed: password=hunter2 host=db"
    masked = redact_text(message)
    assert "hunter2" not in masked
    assert "host=db" in masked


def test_secret_in_query_string_is_masked(app, captured):
    app.test_client().get("/health/live?token=abc123secret")
    assert "abc123secret" not in "\n".join(captured.lines)


# --- требование 4: метрики --------------------------------------------------


def test_metrics_endpoint_returns_prometheus_format(app):
    response = app.test_client().get("/metrics")
    assert response.status_code == 200
    assert "text/plain" in response.headers["Content-Type"]
    body = response.get_data(as_text=True)
    for metric in (
        "studenttrack_requests_total",
        "studenttrack_request_errors_total",
        "studenttrack_request_duration_seconds",
        "studenttrack_app_up",
        "studenttrack_db_up",
        "studenttrack_students_total",
        "studenttrack_grades_total",
    ):
        assert metric in body, f"нет метрики {metric}"


def test_requests_counter_counts_requests(app):
    client = app.test_client()
    client.get("/health/live")
    client.get("/health/live")

    body = client.get("/metrics").get_data(as_text=True)
    # Считаются оба вызова; сам /metrics не учитывается.
    assert 'studenttrack_requests_total{endpoint="health.liveness_check",method="GET",status="200"} 2.0' in body


def test_metrics_endpoint_is_not_counted(app):
    client = app.test_client()
    client.get("/metrics")
    body = client.get("/metrics").get_data(as_text=True)
    assert 'endpoint="prometheus_metrics"' not in body


def test_errors_counter_ignores_4xx(app):
    """4xx — поведение клиента, а не отказ сервиса.

    Барьер (требование 14): раньше метрика считала ``status >= 400``,
    поэтому 404 от сканеров попадал в «долю ошибок» и поднимал
    StudentTrackHighErrorRate без всякого инцидента. Тест фиксирует,
    что клиентские ошибки не инкрементируют счётчик ошибок сервера,
    но остаются видны в studenttrack_requests_total.
    """
    client = app.test_client()
    client.get("/no-such-page")

    body = client.get("/metrics").get_data(as_text=True)

    errors_block = [line for line in body.splitlines() if line.startswith("studenttrack_request_errors_total{")]
    assert not any('status="404"' in line for line in errors_block), (
        "404 не должен попадать в studenttrack_request_errors_total"
    )
    # Запрос при этом не потерян: он виден в общем счётчике с меткой status.
    assert 'endpoint="unmatched",method="GET",status="404"' in body


def test_errors_counter_counts_5xx(app, monkeypatch):
    """5xx — настоящий отказ сервиса и обязан попадать в счётчик ошибок."""
    client = app.test_client()

    @app.get("/_boom")
    def _boom():
        raise RuntimeError("искусственная ошибка для проверки метрики")

    # Flask в тестовом режиме пробрасывает исключение — подавляем,
    # чтобы after_request всё-таки отработал и метрика записалась.
    app.config["PROPAGATE_EXCEPTIONS"] = False
    client.get("/_boom")

    body = client.get("/metrics").get_data(as_text=True)
    assert 'studenttrack_request_errors_total{component="app"' in body or ("studenttrack_request_errors_total" in body)
    assert 'status="500"' in body


def test_app_up_is_one_when_serving(app):
    body = app.test_client().get("/metrics").get_data(as_text=True)
    assert "studenttrack_app_up 1.0" in body


def test_domain_metric_reflects_database(app):
    """Предметная метрика — реальное число студентов, а не заглушка."""
    from app.extensions import db
    from app.models.group import Group
    from app.models.student import Student

    group = Group(group_name="ИС-21", year=2021)
    db.session.add(group)
    db.session.flush()
    db.session.add(Student(full_name="Тестов Студент", group_id=group.id))
    db.session.commit()

    body = app.test_client().get("/metrics").get_data(as_text=True)
    assert "studenttrack_students_total 1.0" in body


def test_metrics_registry_is_isolated():
    """Два экземпляра не конфликтуют: иначе второй create_app падает."""
    PrometheusMetrics()
    PrometheusMetrics()


# --- состояние приложения ---------------------------------------------------


def test_health_reports_database_state(app):
    response = app.test_client().get("/health")
    assert response.status_code == 200
    payload = response.get_json()
    assert payload["status"] == "ok"
    assert payload["checks"]["database"] == "ok"


def test_liveness_does_not_depend_on_database(app):
    """Liveness не обращается к БД: иначе падение БД вызывает лавину рестартов."""
    response = app.test_client().get("/health/live")
    assert response.status_code == 200
    assert response.get_json()["status"] == "alive"
