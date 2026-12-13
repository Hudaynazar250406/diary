# Лабораторная работа №8 — Наблюдаемость, диагностика и итоговый процесс

## 1. Что сделано

Ветка реализации: `feature/lab8-observability`, влита в `main` (merge `b6d5b9c5`).

Стек наблюдаемости развёрнут на VM `lab7-runner` (192.168.56.21) рядом с приложением:

| Компонент | Образ | Порт | Роль |
|---|---|---|---|
| Prometheus | `prom/prometheus:v2.54.1` | 9090 | сбор метрик, вычисление правил |
| Grafana | `grafana/grafana:11.2.0` | 3000 | графический дашборд |
| node-exporter | `prom/node-exporter:v1.8.2` | 9100 (внутр.) | метрики хоста |

Интервал сбора — 15 с, интервал вычисления правил — 15 с.

### 1.1 Структурные журналы (`app/observability.py`)

`JsonFormatter` пишет **одна строка = один JSON-объект**. Поля:

```
timestamp, level, logger, event, request_id, method, path,
status, duration_ms, message, details, exception
```

- `request_id` — uuid4 или значение из заголовка `X-Request-ID`; возвращается
  клиенту в ответе, поэтому запрос склеивается с записями журнала.
- `details` — произвольный словарь события (например `endpoint`, `query`).
- `exception` — текст исключения, тоже прошедший маскирование: DSN с паролем
  не должен попадать в журнал даже из traceback.

### 1.2 Маскировка секретов

`redact_mapping` рекурсивно обходит словарь и заменяет значения ключей
`password`, `token`, `secret`, `authorization`, `cookie`, `csrf`, `dsn` и др.
на `***REDACTED***`. Исходный словарь **не мутируется** — иначе обработчик
журнала менял бы данные запроса.

`redact_text` ловит секреты внутри свободного текста регуляркой: `password=…`,
`token=…` и DSN вида `postgresql://user:pass@host/db`.

Проверка на живом стенде: неудачный вход даёт запись

```json
{"event":"auth.login.failure","details":{"reason":"invalid_credentials",
 "form":{"identifier":"teacher","password":"***REDACTED***"}}}
```

Реальный пароль в журнале — **0 вхождений**.

### 1.3 Метрики (`/metrics`)

| Метрика | Тип | Метки | Смысл |
|---|---|---|---|
| `studenttrack_requests_total` | Counter | `method`, `endpoint`, `status` | все HTTP-запросы |
| `studenttrack_request_errors_total` | Counter | `method`, `endpoint`, `status` | **только 5xx** |
| `studenttrack_request_duration_seconds` | Histogram | `method`, `endpoint` | время ответа, 10 бакетов |
| `studenttrack_app_up` | Gauge | — | процесс отвечает |
| `studenttrack_db_up` | Gauge | — | `SELECT 1` проходит |
| `studenttrack_students_total` | Gauge | — | **предметная**: студентов в БД |
| `studenttrack_grades_total` | Gauge | — | **предметная**: оценок в БД |

Используется собственный `CollectorRegistry`, а не глобальный: иначе повторный
`create_app()` в тестах падает с `Duplicated timeseries`.

Предметные метрики считаются **только в обработчике `/metrics`**, а не на каждом
запросе: `COUNT(*)` на каждый HTTP-запрос — лишняя нагрузка, а Prometheus и так
ходит раз в 15 секунд.

### 1.4 Liveness и readiness

| Эндпоинт | Что проверяет | Ответ при недоступной БД |
|---|---|---|
| `/health` | `SELECT 1` (readiness) | **503**, `{"status":"degraded"}` |
| `/health/live` | только процесс (liveness) | **200**, `{"status":"alive"}` |

Разделение принципиально. Если liveness проверяет базу, то падение PostgreSQL
вызывает лавину перезапусков приложения: контейнер убивают и поднимают заново,
хотя виновата база. Пока БД лежит, перезапуски только удлиняют восстановление.

### 1.5 Дашборд Grafana

14 панелей, дашборд `studenttrack-overview`, провижинится из репозитория
(`allowUiUpdates: false`, uid источника `prometheus`):

6 индикаторов (`stat`): доступность приложения, доступность БД, RPS,
доля 5xx, p95, число студентов.
7 графиков (`timeseries`): запросы по эндпоинтам, ошибки по кодам,
p50/p95/p99, число оценок, CPU, память, диск.
1 таблица: активные алерты.

### 1.6 Алерты

6 правил в 3 группах (`observability/prometheus/alerts.yml`):

| Алерт | Условие | `for` | Severity |
|---|---|---|---|
| `StudentTrackDown` | `up{job="studenttrack"} == 0` | 1m | critical |
| `StudentTrackHighErrorRate` | доля 5xx > 5% | 5m | critical |
| `StudentTrackDatabaseUnavailable` | `studenttrack_db_up == 0` | 1m | critical |
| `StudentTrackHighLatency` | p95 > 1 c | 5m | warning |
| `NodeDiskAlmostFull` | свободно < 15% | 10m | warning |
| `NodeMemoryPressure` | занято > 90% | 5m | warning |

У каждого в `description` — ссылка на раздел runbook.

### 1.7 Конфигурация в репозитории

```
observability/
  prometheus/prometheus.yml      цели, интервалы, подключение правил
  prometheus/alerts.yml          6 правил
  prometheus/entrypoint.sh       подстановка цели + promtool check перед стартом
  grafana/provisioning/          datasource и провайдер дашбордов
  grafana/dashboards/*.json      дашборд как код
docker-compose.observability.yml
.env.observability.example
scripts/observability_check.py   8 структурных проверок, гоняется в CI
scripts/lr8_snapshot.sh          снимок состояния до и после релиза
scripts/seed_demo_data.py        демонстрационные данные
docs/RUNBOOK_LR8.md              диагностика и восстановление
```

## 2. Как запускать

### 2.1 Поднять стек

```bash
cd ~/obs
docker compose -f docker-compose.observability.yml --env-file .env.observability up -d
```

`entrypoint.sh` подставляет адрес приложения из `STUDENTTRACK_TARGET`, проверяет
конфиг через `promtool check config` и только потом запускает Prometheus —
сломанный YAML не доходит до рантайма.

### 2.2 Проверить конфигурацию без запуска

```bash
python scripts/observability_check.py     # 8 структурных проверок
python -m pytest tests/test_observability.py -q
```

### 2.3 Заполнить стенд данными

```bash
docker exec lr8-app python scripts/seed_demo_data.py          # добавить
docker exec lr8-app python scripts/seed_demo_data.py --reset  # пересоздать
```

Скрипт идемпотентен и использует фиксированный seed: набор воспроизводим,
иначе снимки «до» и «после» релиза отличались бы сами по себе.

### 2.4 Снять состояние стенда

```bash
bash scripts/lr8_snapshot.sh BEFORE   # до релиза
bash scripts/lr8_snapshot.sh AFTER    # после релиза
```

## 3. Что показать на защите

1. **`/metrics` в браузере** — открыть `http://192.168.56.23:8080/metrics`,
   показать 7 метрик и предметные значения (16 студентов, 57 оценок).
2. **Prometheus → Targets** — `http://192.168.56.21:9090/targets`, три цели `up`.
3. **Prometheus → Alerts** — `http://192.168.56.21:9090/alerts`, 6 правил.
4. **Grafana** — `http://192.168.56.21:3000`, дашборд `StudentTrack — обзор`.
5. **Инцидент**: остановить БД, показать 503 на `/health`, 200 на `/health/live`,
   `db_up=0` и алерт `firing`. Поднять БД, показать восстановление.
6. **Логи**: `docker logs lr8-app --tail 5` — JSON, `request_id` в каждой строке.
7. **Маскировка**: неудачный вход, показать `***REDACTED***` в журнале.
8. **Барьер**: `pytest tests/test_observability.py -q` — тесты на 4xx и 5xx.
9. **Конфигурация в Git**: `observability/`, `docker-compose.observability.yml`.
10. **Релиз**: `/version` на preprod — commit и digest, `/metrics` = 200.

## 4. Проверка (фактические результаты)

Проверено на стенде **13.12.2026**.

### 4.1 Состояние стенда

```
/health      → 200, {"status":"ok","checks":{"database":"ok"}}
/health/live → 200
/metrics     → 200
app_up=1  db_up=1  students_total=16  grades_total=57
```

Prometheus: 3 цели `up` (node, prometheus, studenttrack), 6 правил, 0 горящих.
Grafana 11.2.0: `database: ok`, дашборд 14 панелей.

### 4.2 Сценарий отказа (требование «диагностика»)

Остановка `lr8-test-db`:

| Что | Значение |
|---|---|
| `/health/live` | **200** — контейнер жив, перезапуска нет |
| `/health` | **503**, `database: unavailable` |
| `studenttrack_db_up` | **0** |
| Журнал | `level=ERROR path=/health status=503` |
| Алерт | `StudentTrackDatabaseUnavailable` → **firing (critical)** |

После `docker start lr8-test-db` — `/health` 200, `db_up=1`, алертов 0.

### 4.3 Релиз на preprod

| | До релиза | После релиза |
|---|---|---|
| `/metrics` | **404** | **200** |
| `/version` | старый | `b6d5b9c5` + `sha256:efc9d15f` |
| `/health` | 200 | 200, database ok |

Пайплайн `main` (64): `publish` — success, образ в registry
`192.168.56.22:5050`; `deploy_preproduction` — success.

### 4.4 Тесты и проверки

```
pytest (полный набор)                → 176 passed
pytest tests/test_observability.py   → 30 passed
ruff format --check                  → 61 файл, форматирование в порядке
flake8 --config=setup.cfg            → без замечаний
scripts/observability_check.py       → конфигурация прошла проверку
```

## 5. Дефекты, найденные при работе, и что исправлено

Дефекты найдены не чтением кода, а воспроизведением инцидента и релизом.

### 5.1 4xx считались ошибками сервера

`observe()` инкрементировал `studenttrack_request_errors_total` при
`status >= 400`. Любой 404 от сканера поднимал «долю ошибок» и включал
`StudentTrackHighErrorRate` без всякого инцидента.

Исправлено на `status >= 500`. Клиентские ошибки не теряются — видны в
`studenttrack_requests_total` через метку `status`.

### 5.2 Ложное срабатывание алерта на пустом стенде

`StudentTrackHighErrorRate` показывал **75 %** при полном отсутствии
пользовательского трафика. Причина: `/metrics` исключён из счётчика (иначе
сам scrape искажал бы статистику), поэтому единственными запросами остаются
пробы `/health`. Когда БД лежит, каждая проба даёт 503 — доля «ошибок» растёт
до 75 % при нулевом трафике.

Исправлено: числитель и знаменатель ограничены
`endpoint!~"health.*|prometheus_metrics"`. Недоступность БД уже покрыта
отдельным алертом `StudentTrackDatabaseUnavailable`.

### 5.3 Панели Grafana показывали историю вместо текущего значения

Stat-панели рисовали ~25 плиток — по одной на каждый замер за выбранный
период. Красные квадраты оставались от давно прошедшего инцидента и читались
как текущая авария.

Причина: не были заданы `reduceOptions.values: false` и `instant: true`.
Исправлено во всех шести индикаторах.

### 5.4 Логин в registry под не тем пользователем (Ansible)

`docker compose up` идёт под `studenttrack_user`, а креды registry docker
хранит в `$HOME/.docker/config.json` — у каждого пользователя свой. Логин же
выполнялся под `deploy_user` (`test`), поэтому `studenttrack` оставался без
авторизации:

```
pull access denied ... no basic auth credentials
```

Проявлялось только на новом теге: пока образ в локальном кэше, pull не нужен.
Поймано на деплое ЛР8. Исправлено — `become_user: studenttrack_user`.

### 5.5 Тесты стирали демонстрационные данные

`TEST_DATABASE_URL` указывал на ту же базу `studenttrack_test`, что использует
работающее приложение. `conftest.py` пересоздаёт таблицы — демо-данные
исчезали, дашборд показывал нули.

Создана отдельная база `studenttrack_ci_test`; тесты гоняются только против неё.

## 6. Барьеры, которые не дают дефектам вернуться

Автоматические:

| Барьер | Что ловит |
|---|---|
| `test_errors_counter_ignores_4xx` | 404 не попадает в счётчик ошибок |
| `test_errors_counter_counts_5xx` | 500 попадает |
| `test_metrics_endpoint_is_not_counted` | scrape не искажает статистику |
| `test_liveness_does_not_depend_on_database` | liveness не трогает БД |
| `observability_check.py`: stat-панели | отсутствие `values: false` / `instant` |
| `observability_check.py`: секреты | пароль в конфиге наблюдаемости |
| `observability_check.py`: datasource uid | дашборд не найдёт источник |
| job `observability-check` в CI | всё перечисленное до мержа |
| job `sast` (bandit) | небезопасные вызовы в коде |

Проверка барьера откатом: при удалении `values: false` из панели
`observability_check.py` падает с `exit 1` и указывает конкретную панель.

Организационные:

- алерт без сценария отказа на защите не добавляется — иначе шум, который
  приводит к игнорированию настоящих уведомлений;
- у каждого алерта в `description` ссылка на раздел runbook: дежурный знает,
  что делать, до того как откроет дашборд;
- изменение `observability/` проходит через CI-проверку, а не «поправил в UI».

## 7. Соответствие требованиям

| Пункт | Где подтверждается |
|---|---|
| 1–3. Структурные журналы, поля, отсутствие секретов | `app/observability.py`, `tests/test_observability.py` |
| 4. Метрики запросов, ошибок, времени, состояния, предметная | `/metrics`, 7 метрик |
| 5–6. Сбор метрик, панель, инфраструктурные метрики | Prometheus + Grafana + node-exporter |
| 7–8. Панель и правило обнаружения | 14 панелей, 6 правил |
| 9–10. Инструкция диагностики, конфигурация в репозитории | `docs/RUNBOOK_LR8.md`, `observability/` |
| 11–16. Итоговое изменение, сценарий отказа, выводы | разделы 4.2, 4.3, 5, 6 этого отчёта |

## 8. Ограничения

Честно о том, чего нет:

- **Нет централизованного хранилища журналов** (Loki/ELK/Splunk). Журналы
  пишутся в stdout и читаются `docker logs`. Для одного стенда этого хватает,
  для нескольких узлов — нет: поиск по `request_id` не выйдет за пределы
  контейнера. Осознанное решение по масштабу, а не пробел.
- **Алерты не доставляются наружу** — только состояние `firing` в Prometheus
  и таблица на дашборде. Alertmanager не развёрнут, получателя уведомлений
  (почта, мессенджер) в задании нет.
- **Метрики не защищены авторизацией.** `/metrics` отдаётся без токена:
  на стенде это допустимо, в проде — нет, там нужен либо mTLS, либо
  reverse-proxy с basic-auth.
- **Дашборд не покрывает бизнес-разрезы** (успеваемость по группам,
  распределение оценок) — только то, что нужно для эксплуатации.
- **`publish` в MR-пайплайне не выполняется** по правилам CI: образ
  публикуется только из `main` или по тегу. Поэтому требование «релиз»
  закрывается после мержа.
