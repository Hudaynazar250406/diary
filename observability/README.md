# Конфигурация наблюдаемости

Всё, что нужно для подъёма стека, лежит здесь и версионируется в git.
Дашборд и правила алертов — тоже код: их можно отревьюить в merge request
и откатить через `git revert`.

## Состав

```
prometheus/
  prometheus.yml      цели сбора, интервалы, подключение правил
  alerts.yml          6 правил в 3 группах
  entrypoint.sh       подстановка цели + promtool check перед стартом
grafana/
  provisioning/
    datasources/prometheus.yml   источник с фиксированным uid: prometheus
    dashboards/studenttrack.yml  провайдер дашбордов
  dashboards/
    studenttrack-overview.json   14 панелей
```

## Запуск

```bash
cd ~/obs
docker compose -f docker-compose.observability.yml --env-file .env.observability up -d
```

Переменные — в `.env.observability` (в `.gitignore`), образец —
`.env.observability.example` в корне репозитория.

| Переменная | Назначение | По умолчанию |
|---|---|---|
| `STUDENTTRACK_TARGET` | адрес приложения для scrape | `lr8-app:5000` |
| `PROMETHEUS_PORT` | порт Prometheus | `9090` |
| `GRAFANA_PORT` | порт Grafana | `3000` |
| `GRAFANA_ADMIN_PASSWORD` | пароль администратора | — (обязательна) |

## Проверка конфигурации

```bash
python scripts/observability_check.py
```

Восемь проверок, все выполняются в CI (job `observability-check`):

1. `check_required_files` — наличие всех файлов конфигурации;
2. `check_metrics_declared` — метрики, объявленные в коде, присутствуют
   в дашборде;
3. `check_alerts_declared` — объявленные алерты присутствуют в `alerts.yml`;
4. `check_dashboard` — панели на месте, у каждой задан источник, ссылки
   на метрики известны, у `stat`-панелей заданы `values: false`, `calcs`
   и `instant: true` (иначе панель рисует историю плитками вместо текущего
   значения);
5. `check_datasource_uid_matches` — uid источника в дашборде совпадает
   с провижинингом;
6. `check_prometheus_scrapes_app` — Prometheus собирает и приложение,
   и инфраструктуру, и подключает файл правил;
7. `check_no_secrets` — в конфигурации нет секретов;
8. `check_compose_hardening` — compose не публикует лишние порты
   и не запускается привилегированным.

## Prometheus

Интервал сбора и вычисления правил — 15 с. Цели:

| Job | Адрес | Что собирает |
|---|---|---|
| `studenttrack` | `lr8-app:5000/metrics` | метрики приложения |
| `node` | `node-exporter:9100` | CPU, память, диск хоста |
| `prometheus` | `localhost:9090` | метрики самого Prometheus |

`entrypoint.sh` перед стартом подставляет адрес приложения в шаблон
и вызывает `promtool check config` — сломанный YAML не доходит до рантайма.

## Grafana

Источник данных провижинится с `uid: prometheus` и `isDefault: true`.
Дашборд — с `allowUiUpdates: false`: правки в интерфейсе не сохраняются,
чтобы дашборд не расходился с репозиторием.

Панели-индикаторы обязаны иметь `reduceOptions.values: false` и
`instant: true`. Без этого на range-запросе каждая точка ряда становится
отдельной плиткой, и панель «Доступность БД» превращается в мозаику
из истории: красные квадраты от давно прошедшего инцидента читаются
как текущая авария. Проверяется пунктом 5 в `observability_check.py`.

## Алерты

Правило добавляется только вместе со сценарием отказа на защите —
иначе это шум, из-за которого начинают игнорировать настоящие уведомления.
У каждого алерта в `description` есть ссылка на раздел runbook.

Подробная диагностика — `docs/RUNBOOK_LR8.md`.
