# nginx с зашитой конфигурацией.
# Образ собирается вместо bind-mount ./nginx/nginx.conf: в DinD (GitLab CI)
# daemon не видит файловую систему job-контейнера, поэтому конфигурация
# передаётся через build context. Локально поведение идентично.
FROM nginx:1.29-alpine@sha256:5616878291a2eed594aee8db4dade5878cf7edcb475e59193904b198d9b830de

# Обновление пакетов Alpine: в закреплённом образе остаются версии с известными
# уязвимостями HIGH, исправления для которых уже опубликованы в репозитории.
RUN apk upgrade --no-cache

COPY nginx.conf /etc/nginx/conf.d/default.conf

# Значение upstream по умолчанию. default.conf подключает этот файл через
# include, поэтому без него nginx не стартует (emerg: No such file or directory).
# В blue-green деплое файл перекрывается монтированием deploy/upstream.conf.
COPY upstream.conf /etc/nginx/upstream.conf

# Проверка на этапе сборки: незапускаемый образ не должен доехать до registry.
RUN nginx -t
