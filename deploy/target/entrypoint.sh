#!/bin/sh
# Точка входа pre-production сервера: ключ доступа из переменной окружения,
# доступ к docker-сокету хоста для пользователя deploy.
set -eu

: "${AUTHORIZED_KEY:?Set AUTHORIZED_KEY to the pipeline public key}"

mkdir -p /home/deploy/.ssh
printf '%s\n' "$AUTHORIZED_KEY" > /home/deploy/.ssh/authorized_keys
chmod 700 /home/deploy/.ssh
chmod 600 /home/deploy/.ssh/authorized_keys
chown -R deploy:deploy /home/deploy/.ssh

# Пользователь deploy должен иметь доступ к сокету демона: на реальном сервере
# это членство в группе docker, здесь — группа, которой принадлежит сокет.
if [ -S /var/run/docker.sock ]; then
  sock_gid="$(stat -c '%g' /var/run/docker.sock)"
  group_name="$(getent group "$sock_gid" | cut -d: -f1)"
  if [ -z "$group_name" ]; then
    addgroup -g "$sock_gid" docksock
    group_name=docksock
  fi
  addgroup deploy "$group_name" 2>/dev/null || true
fi

exec /usr/sbin/sshd -D -e
