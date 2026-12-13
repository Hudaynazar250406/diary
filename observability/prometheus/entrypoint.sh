#!/bin/sh
# Подстановка адреса приложения в конфиг Prometheus перед стартом.
#
# Prometheus не умеет читать переменные окружения в конфиге, а адрес
# приложения разный: на стенде это preprod VM, локально — сервис web.
# Держим один конфиг в репозитории и подставляем target при запуске,
# вместо того чтобы хранить две почти одинаковые копии.
set -eu

: "${STUDENTTRACK_TARGET:?Set STUDENTTRACK_TARGET, e.g. 192.168.56.23:8080 or web:5000}"

sed "s|__STUDENTTRACK_TARGET__|${STUDENTTRACK_TARGET}|g" \
    /etc/prometheus/prometheus.yml.tmpl \
    > /etc/prometheus/prometheus.yml

# Валидация конфига до старта: Prometheus падает с понятной ошибкой
# сразу, а не через минуту в цикле перезапуска.
promtool check config /etc/prometheus/prometheus.yml

exec /bin/prometheus \
    --config.file=/etc/prometheus/prometheus.yml \
    --storage.tsdb.path=/prometheus \
    --storage.tsdb.retention.time=15d \
    --web.console.libraries=/usr/share/prometheus/console_libraries \
    --web.console.templates=/usr/share/prometheus/consoles
