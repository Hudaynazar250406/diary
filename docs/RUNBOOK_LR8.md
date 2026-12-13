# Инструкция по диагностике и восстановлению StudentTrack (ЛР8)

Документ отвечает на вопрос «что делать, когда загорелся алерт» — и, что
важнее, «как по журналам и метрикам найти виновника, а не гадать».

Принцип, который здесь соблюдается: **сначала смотрим, потом делаем**.
Каждый шаг диагностики — это чтение. Изменения начинаются только после
того, как причина подтверждена двумя независимыми источниками (метрика
и журнал). Это защита от «полечили симптом, причина осталась».

---

## 1. Куда смотреть в первую очередь

| Что | Адрес | Зачем |
|---|---|---|
| Grafana | `http://192.168.56.21:3000` | Общая картина: что горит |
| Prometheus | `http://192.168.56.21:9090` | Проверить сырое выражение и `targets` |
| Алерты | `http://192.168.56.21:9090/alerts` | Что в состоянии `firing` / `pending` |
| Приложение | `http://192.168.56.23:8080` | Проверка пользовательского пути |
| `/health` | `http://192.168.56.23:8080/health` | Живо ли приложение и видит ли БД |
| `/metrics` | `http://192.168.56.23:8080/metrics` | Сырые метрики, если Grafana недоступна |

Первые три команды при любом алерте:

```bash
# 1. Что горит
curl -s http://192.168.56.21:9090/api/v1/alerts | python3 -m json.tool

# 2. Собираются ли метрики вообще
curl -s 'http://192.168.56.21:9090/api/v1/targets?state=active' \
  | python3 -c 'import json,sys; [print(t["labels"]["job"], t["health"], t["lastError"]) for t in json.load(sys.stdin)["data"]["activeTargets"]]'

# 3. Что отвечает приложение
curl -si http://192.168.56.23:8080/health | head -20
```

Если Prometheus показывает `health: down` для job `studenttrack` — проблема
не в приложении, а в доступности `/metrics`. Тогда следующий шаг — проверка
контейнеров, а не чтение журналов приложения.

---

## 2. Таблица «симптом → метрика → журнал → действие»

Это основной раздел: по симптому находится метрика, по метрике — журнал,
по журналу — действие.

| Симптом | Метрика | Что искать в журнале | Действие |
|---|---|---|---|
| Сайт не открывается совсем | `up{job="studenttrack"} == 0` | журнал не пишется — процесс мёртв | `docker compose ps`, перезапуск контейнера, проверка логов контейнера |
| Ошибки 500 на части запросов | `studenttrack_request_errors_total{status=~"5.."}` | `level=ERROR`, `event=http_request`, `status=500` | найти `request_id`, найти полный traceback, откатить релиз |
| Приложение отвечает 503 | `studenttrack_db_up == 0` | `event=http_request`, `status=503`, `path=/health` | проверить контейнер БД, DSN, свободное место |
| Всё медленно | `histogram_quantile(0.95, …) > 1` | `duration_ms` в записях `http_request` | найти самый медленный `endpoint`, проверить CPU и БД |
| Запросы не идут | `rate(studenttrack_requests_total[5m]) == 0` при `up == 1` | журнал пуст | проверить nginx и upstream-конфиг |
| Диск кончается | `node_filesystem_avail_bytes` | ошибки записи, `No space left on device` | очистить журналы Docker, старые образы |
| Контейнер перезапускается | `up` мигает 0/1 | паузы в журнале, старт каждые N секунд | `docker inspect` → `OOMKilled` или код выхода |
| Неверная конфигурация | приложение не стартует | traceback при импорте/подключении | сравнить env с `.env.deploy.example` |

---

## 3. Разбор конкретных инцидентов

### 3.1. Приложение недоступно (`StudentTrackDown`)

```bash
# На preprod
ssh test@192.168.56.23
cd ~/studenttrack-release 2>/dev/null || cd /opt/studenttrack

docker compose ps
docker compose logs --tail=100 web-blue
docker compose logs --tail=100 nginx
```

Признаки и что они значат:

- `Exited (137)` — процесс убит по памяти (`OOMKilled`). Смотреть
  `docker inspect --format '{{.State.OOMKilled}}' <container>`.
- `Exited (1)` сразу после старта — ошибка конфигурации или миграций.
  Читать последние 30 строк журнала, искать `Traceback`.
- Контейнер `Up (unhealthy)` — процесс жив, но `/health` отдаёт не 200.
  Значит не отвечает БД: переходим к 3.2.

Восстановление:

```bash
# Откат на предыдущий релиз (blue-green, переключение трафика обратно)
cd ~/studenttrack-release
./scripts/rollback.sh
curl -sf http://localhost:8080/health && echo "восстановлено"
```

### 3.2. Приложение не видит базу (`StudentTrackDatabaseUnavailable`)

```bash
docker compose ps db
docker compose logs --tail=50 db
docker exec -it $(docker compose ps -q db) pg_isready -U "$POSTGRES_USER"
```

Типичные причины:

| Причина | Признак в журнале БД | Действие |
|---|---|---|
| БД остановлена | журнала нет, контейнер `Exited` | `docker compose up -d db` |
| Неверный пароль/DSN | `password authentication failed` | сверить env с секретом в Vault |
| Кончились соединения | `too many clients already` | проверить `pool_size`, перезапустить web |
| Кончилось место | `No space left on device` | освободить диск, затем перезапуск |

Важно: при падении БД приложение **не перезапускается** само — liveness
(`/health/live`) не зависит от базы. Это сделано специально, чтобы лавина
рестартов не мешала восстановлению.

### 3.3. Медленные ответы (`StudentTrackHighLatency`)

```bash
# Кто именно тормозит: разбивка p95 по эндпоинтам
curl -s 'http://192.168.56.21:9090/api/v1/query' \
  --data-urlencode 'query=histogram_quantile(0.95, sum by (endpoint, le) (rate(studenttrack_request_duration_seconds_bucket[5m])))' \
  | python3 -c 'import json,sys; [print(r["metric"].get("endpoint"), r["value"][1]) for r in json.load(sys.stdin)["data"]["result"]]'
```

Затем найти конкретные запросы в журнале по `duration_ms`:

```bash
docker compose logs web-blue | grep '"event":"http_request"' \
  | python3 -c '
import json,sys
rows=[json.loads(l) for l in sys.stdin if l.startswith("{")]
for r in sorted(rows, key=lambda r: r.get("duration_ms") or 0, reverse=True)[:10]:
    print(r["duration_ms"], r["method"], r["path"], r["status"], r["request_id"])'
```

Если медленный эндпоинт — не тот, что раньше, и это совпало с релизом,
это регрессия новой версии: откат по 3.1.

### 3.4. Ошибки после релиза (`StudentTrackHighErrorRate`)

```bash
# Найти ошибки и сгруппировать по эндпоинту
docker compose logs web-blue | grep '"level":"ERROR"' \
  | python3 -c '
import json,sys,collections
rows=[json.loads(l) for l in sys.stdin if l.startswith("{")]
c=collections.Counter((r["method"], r["path"], r["status"]) for r in rows)
for (m,p,s),n in c.most_common(10): print(n, m, p, s)'
```

Затем взять `request_id` одной из ошибок и найти все записи этого запроса —
так видно путь запроса целиком, включая событие домена:

```bash
docker compose logs web-blue | grep 'REQUEST_ID_ЗДЕСЬ'
```

Если ошибки начались сразу после выкладки и их нет на предыдущей версии —
это регрессия. Действие: `./scripts/rollback.sh`, затем разбор в ветке.

### 3.5. Диск заполнен (`NodeDiskAlmostFull`)

```bash
df -h /
docker system df
# Что занимает больше всего
sudo du -sh /var/lib/docker/containers/* 2>/dev/null | sort -rh | head -5
```

Безопасная очистка (не трогая работающие контейнеры):

```bash
# Журналы контейнеров старше текущего запуска
sudo find /var/lib/docker/containers -name '*-json.log' -size +100M \
  -exec truncate -s 0 {} \;
# Неиспользуемые образы и слои
docker image prune -f
docker builder prune -f
```

---

## 4. Что делать после восстановления

1. **Убедиться, что метрики вернулись в норму**, а не просто «сайт открылся»:
   `up == 1`, `studenttrack_db_up == 1`, доля 5xx < 1%, p95 < 1 c.
2. **Зафиксировать состояние системы** (требование 12) — команды в
   `docs/ЛР8-инцидент.md`, раздел «Снимок состояния».
3. **Закрыть причину, а не симптом.** Если инцидент мог быть поймал раньше —
   добавить барьер: тест, проверку в CI, метрику или алерт
   (требование 14). Барьер считается добавленным только когда показано,
   что он **срабатывает** на воспроизведении проблемы.
4. **Обновить этот документ.** Если при диагностике не хватило метрики
   или поля в журнале — значит, следующий раз тоже не хватит.

---

## 5. Чего в этом документе намеренно нет

- Автоматического «самолечения» по алерту. Автоматический откат опасен
  без человека: причина может быть в данных или во внешней системе,
  и откат кода её не устранит, зато скроет.
- Порогов «на глаз». Все пороги заданы в `observability/prometheus/alerts.yml`
  и меняются через MR, а не в интерфейсе.
