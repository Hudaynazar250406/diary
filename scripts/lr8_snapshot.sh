#!/bin/bash
# Снимок состояния системы для ЛР8 (требование 12).
# Использование: ./snapshot.sh <метка>   например: ./snapshot.sh before
set -u
LABEL="${1:-snapshot}"
PROM=http://localhost:9090

q() {
  # Значение instant-запроса Prometheus в одну строку.
  curl -s --get --data-urlencode "query=$1" "$PROM/api/v1/query" \
    | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else "нет данных")'
}

echo "==================== СНИМОК: $LABEL ===================="
echo "время: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
echo
echo "--- 1. Приложение /health ---"
sudo -n docker exec studenttrack-observability-prometheus-1 \
  wget -qO- http://lr8-app:5000/health 2>&1 || echo "НЕДОСТУПНО"
echo
echo "--- 2. Метрики состояния ---"
echo "studenttrack_app_up        = $(q studenttrack_app_up)"
echo "studenttrack_db_up         = $(q studenttrack_db_up)"
echo "studenttrack_students_total= $(q studenttrack_students_total)"
echo "requests_total (rate 5m)   = $(q 'sum(rate(studenttrack_requests_total[5m]))')"
echo "errors_total (rate 5m)     = $(q 'sum(rate(studenttrack_request_errors_total[5m]))')"
echo "p95 latency                = $(q 'histogram_quantile(0.95, sum by (le) (rate(studenttrack_request_duration_seconds_bucket[5m])))')"
echo
echo "--- 3. Состояние контейнеров ---"
sudo -n docker ps --format '{{.Names}}\t{{.Status}}' | grep -E 'lr8-app|lr8-test-db|observability'
echo
echo "--- 4. Цели Prometheus ---"
curl -s "$PROM/api/v1/targets?state=active" \
  | python3 -c 'import json,sys; [print("  ", t["labels"]["job"], "=", t["health"]) for t in json.load(sys.stdin)["data"]["activeTargets"]]'
echo
echo "--- 5. Активные алерты ---"
curl -s "$PROM/api/v1/alerts" \
  | python3 -c 'import json,sys; a=json.load(sys.stdin)["data"]["alerts"]; print("  firing:", len(a)); [print("  -", x["labels"]["alertname"], x["state"]) for x in a]'
echo
echo "--- 6. Последние записи журнала (5) ---"
sudo -n docker logs lr8-app 2>&1 | tail -5
echo "========================================================"
