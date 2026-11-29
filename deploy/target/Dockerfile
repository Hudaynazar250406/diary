FROM alpine:3.21

# Pre-production "сервер" для демонстрации ЛР6: SSH-доступ отдельной учётной
# записью + docker CLI, который работает с демоном хоста через проброшенный сокет.
RUN apk add --no-cache openssh-server docker-cli docker-cli-compose bash curl tzdata \
    && ssh-keygen -A \
    && adduser -D -s /bin/bash deploy \
    && passwd -d deploy \
    && mkdir -p /home/deploy/.ssh /srv/diary \
    && chown -R deploy:deploy /home/deploy /srv/diary \
    && printf '%s\n' 'PasswordAuthentication no' 'PermitRootLogin no' 'PubkeyAuthentication yes' >> /etc/ssh/sshd_config

# Обёртка docker: SSH-сессия не наследует переменные контейнера, поэтому
# адрес docker API задаётся здесь, а не только через environment.
RUN printf '%s\n' '#!/bin/sh' 'export DOCKER_HOST="${DOCKER_HOST:-unix:///var/run/docker.sock}"' 'exec /usr/bin/docker "$@"' > /usr/local/bin/docker \
    && chmod +x /usr/local/bin/docker

COPY release-tool.sh /usr/local/bin/release-tool
RUN chmod +x /usr/local/bin/release-tool

COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 22

ENTRYPOINT ["/entrypoint.sh"]
