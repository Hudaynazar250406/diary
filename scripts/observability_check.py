#!/usr/bin/env python3
"""Статическая проверка конфигурации наблюдаемости (ЛР8).

Запускается в CI отдельным job. Задача — поймать до выкладки ошибки,
которые в рантайме выглядят как «мониторинг молчит», а не как падение:
удалённый алерт, дашборд без источника данных, ссылка на метрику,
которой приложение не отдаёт, секрет в конфиге.

Проверки намеренно структурные: скрипт не запускает Prometheus, поэтому
работает быстро и не требует Docker. Полноценная проверка конфига
выполняется в самом контейнере (`promtool check config` в entrypoint).
"""

from __future__ import annotations

import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

PROMETHEUS = ROOT / "observability" / "prometheus"
GRAFANA = ROOT / "observability" / "grafana"

REQUIRED_FILES = [
    ROOT / "app" / "observability.py",
    ROOT / "docker-compose.observability.yml",
    PROMETHEUS / "prometheus.yml",
    PROMETHEUS / "alerts.yml",
    PROMETHEUS / "entrypoint.sh",
    GRAFANA / "provisioning" / "datasources" / "prometheus.yml",
    GRAFANA / "provisioning" / "dashboards" / "studenttrack.yml",
    GRAFANA / "dashboards" / "studenttrack-overview.json",
    ROOT / "docs" / "RUNBOOK_LR8.md",
]

#: Метрики, которые приложение обязано отдавать (требование 4).
REQUIRED_METRICS = (
    "studenttrack_requests_total",
    "studenttrack_request_errors_total",
    "studenttrack_request_duration_seconds",
    "studenttrack_app_up",
    "studenttrack_db_up",
    "studenttrack_students_total",
    "studenttrack_grades_total",
)

#: Алерты, которые обязаны существовать (требование 8).
REQUIRED_ALERTS = (
    "StudentTrackDown",
    "StudentTrackHighErrorRate",
    "StudentTrackHighLatency",
    "StudentTrackDatabaseUnavailable",
    "NodeDiskAlmostFull",
)

#: Панели дашборда, обязательные по требованию 7.
REQUIRED_DASHBOARD_TOPICS = (
    "Доступность приложения",
    "Доступность БД",
    "Запросов в секунду",
    "Доля ошибок 5xx",
    "p95 времени ответа",
    "CPU хоста",
    "Память хоста",
    "Свободное место на диске",
    "Студентов в системе",
)

#: Признаки секретов, которых не должно быть в конфигах наблюдаемости.
SECRET_PATTERNS = (
    re.compile(r"password\s*=\s*[^\s$\"'{][^\s\"']*", re.IGNORECASE),
    re.compile(r"(token|api[_-]?key)\s*=\s*[^\s$\"'{][^\s\"']*", re.IGNORECASE),
    re.compile(r"BEGIN (OPENSSH|RSA|PRIVATE) "),
    re.compile(r"glpat-[A-Za-z0-9_-]{20,}"),
)

#: Значения-заглушки допустимы: это пример, а не секрет.
PLACEHOLDERS = ("change-me", "${", "$", "<", "example", "xxx")


def fail(message: str) -> None:
    print(f"FAIL: {message}", file=sys.stderr)
    raise SystemExit(1)


def check_required_files() -> None:
    missing = [str(path.relative_to(ROOT)) for path in REQUIRED_FILES if not path.is_file()]
    if missing:
        fail("нет обязательных файлов наблюдаемости: " + ", ".join(missing))


def check_metrics_declared() -> None:
    source = (ROOT / "app" / "observability.py").read_text(encoding="utf-8")
    missing = [metric for metric in REQUIRED_METRICS if metric not in source]
    if missing:
        fail("приложение не объявляет метрики: " + ", ".join(missing))


def check_alerts_declared() -> None:
    text = (PROMETHEUS / "alerts.yml").read_text(encoding="utf-8")
    missing = [alert for alert in REQUIRED_ALERTS if f"alert: {alert}" not in text]
    if missing:
        fail("нет правил алертов: " + ", ".join(missing))

    # У каждого алерта должен быть непустой expr и описание действий:
    # алерт без описания бесполезен дежурному.
    blocks = re.split(r"\n\s*-\s+alert:", text)[1:]
    for block in blocks:
        name = block.split("\n", 1)[0].strip()
        if "expr:" not in block:
            fail(f"у алерта {name} нет выражения expr")
        if "description:" not in block:
            fail(f"у алерта {name} нет description")


def check_dashboard() -> None:
    dashboard = json.loads((GRAFANA / "dashboards" / "studenttrack-overview.json").read_text(encoding="utf-8"))
    panels = dashboard.get("panels", [])
    if not panels:
        fail("дашборд пуст")

    titles = " | ".join(panel.get("title", "") for panel in panels)
    missing = [topic for topic in REQUIRED_DASHBOARD_TOPICS if topic not in titles]
    if missing:
        fail("на дашборде нет панелей: " + ", ".join(missing))

    # Панель без datasource молча показывает «No data» — это классическая
    # ошибка при ручном редактировании JSON.
    for panel in panels:
        if "datasource" not in panel:
            fail(f"у панели «{panel.get('title')}» не задан источник данных")

    # Все выражения панелей должны ссылаться на существующие метрики
    # или на инфраструктурные метрики node-exporter.
    expressions = " ".join(target.get("expr", "") for panel in panels for target in panel.get("targets", []))
    unknown = re.findall(r"\b(studenttrack_[a-z_]+)", expressions)
    allowed = set(REQUIRED_METRICS) | {"studenttrack_request_duration_seconds_bucket"}
    stray = sorted({name for name in unknown if name not in allowed})
    if stray:
        fail("дашборд ссылается на неизвестные метрики: " + ", ".join(stray))

    # Панель-индикатор (stat) обязана показывать ОДНО текущее значение.
    # Без values:false и instant:true Grafana на range-запросе рисует
    # плитку на каждую точку ряда, и «Доступность БД» превращается в
    # мозаику из истории: красные квадраты остаются от давно прошедшего
    # инцидента и выглядят как текущая авария.
    for panel in panels:
        if panel.get("type") != "stat":
            continue
        options = panel.get("options", {})
        reduce_options = options.get("reduceOptions", {})
        if not reduce_options.get("calcs"):
            fail(f"у панели «{panel.get('title')}» не задан расчёт (reduceOptions.calcs)")
        if reduce_options.get("values") is not False:
            fail(
                f"у панели «{panel.get('title')}» не выставлено values: false — "
                "она покажет всю историю плитками вместо текущего значения"
            )
        for target in panel.get("targets", []):
            if not target.get("instant"):
                fail(
                    f"у панели «{panel.get('title')}» запрос не мгновенный (instant: true) — "
                    "stat-панель должна брать последнюю точку, а не ряд"
                )


def check_datasource_uid_matches() -> None:
    """Дашборд ссылается на uid=prometheus — источник обязан иметь такой uid."""
    datasource = (GRAFANA / "provisioning" / "datasources" / "prometheus.yml").read_text(encoding="utf-8")
    if "uid: prometheus" not in datasource:
        fail("у источника данных Grafana нет uid: prometheus, дашборд не найдёт его")


def check_prometheus_scrapes_app() -> None:
    config = (PROMETHEUS / "prometheus.yml").read_text(encoding="utf-8")
    if "job_name: studenttrack" not in config:
        fail("Prometheus не собирает метрики приложения (нет job studenttrack)")
    if "job_name: node" not in config:
        fail("Prometheus не собирает инфраструктурные метрики (нет job node)")
    if "rule_files" not in config or "alerts.yml" not in config:
        fail("Prometheus не подключает файл правил алертов")


def check_no_secrets() -> None:
    candidates = list(PROMETHEUS.glob("*.yml")) + list(GRAFANA.rglob("*.yml"))
    candidates += [ROOT / "docker-compose.observability.yml", ROOT / ".env.observability.example"]
    for path in candidates:
        if not path.is_file():
            continue
        text = path.read_text(encoding="utf-8")
        for pattern in SECRET_PATTERNS:
            for match in pattern.finditer(text):
                value = match.group(0)
                if any(placeholder in value.lower() for placeholder in PLACEHOLDERS):
                    continue
                fail(f"возможный секрет в {path.relative_to(ROOT)}: {value}")


def check_compose_hardening() -> None:
    compose = (ROOT / "docker-compose.observability.yml").read_text(encoding="utf-8")
    if ":?Set " not in compose:
        fail("обязательные переменные окружения не проверяются на непустоту")
    # Регрессия из прототипа: сеть internal: true не даёт Prometheus
    # достучаться до приложения на другом хосте.
    if re.search(r"internal:\s*true", compose):
        fail("сеть стека помечена internal: true — сбор метрик с другого хоста невозможен")
    if "node-exporter" not in compose:
        fail("нет node-exporter: инфраструктурные метрики не собираются")


def main() -> None:
    check_required_files()
    check_metrics_declared()
    check_alerts_declared()
    check_dashboard()
    check_datasource_uid_matches()
    check_prometheus_scrapes_app()
    check_no_secrets()
    check_compose_hardening()
    print("Конфигурация наблюдаемости прошла проверку.")


if __name__ == "__main__":
    main()
