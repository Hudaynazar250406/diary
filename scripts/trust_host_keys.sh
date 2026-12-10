#!/usr/bin/env bash
# Принять SSH host keys стенда в known_hosts ДО первого запуска Ansible.
#
# Зачем: в ansible.cfg стоит host_key_checking = True (проверка ключей хостов
# включена — отключать её нельзя, это дыра в безопасности). На «свежей» машине
# Ansible при первом подключении спросит:
#   The authenticity of host '192.168.56.20' can't be established.
#   ED25519 key fingerprint is SHA256:...
#   Are you sure you want to continue connecting (yes/no/[fingerprint])?
# а в неинтерактивном запуске (CI, скрипты, cron) просто упадёт:
#   Host key verification failed.
#
# Этот скрипт делает то же самое, но детерминированно: сканирует ключи хостов
# и складывает их в known_hosts. Старые записи для этих адресов удаляются,
# чтобы после пересоздания VM (новый host key) не было конфликта ключей.
#
# Использование:
#   bash scripts/trust_host_keys.sh                      # адреса по умолчанию
#   bash scripts/trust_host_keys.sh 192.168.56.30        # свои адреса
set -euo pipefail

KNOWN_HOSTS="${KNOWN_HOSTS:-$HOME/.ssh/known_hosts}"
HOSTS=("$@")

if [ ${#HOSTS[@]} -eq 0 ]; then
  HOSTS=(192.168.56.20 192.168.56.21 192.168.56.22 192.168.56.23)
fi

mkdir -p "$(dirname "$KNOWN_HOSTS")"
touch "$KNOWN_HOSTS"
chmod 600 "$KNOWN_HOSTS"

failed=0
for host in "${HOSTS[@]}"; do
  # Убираем возможную старую запись (после пересоздания VM ключ меняется).
  ssh-keygen -R "$host" -f "$KNOWN_HOSTS" >/dev/null 2>&1 || true

  keys="$(ssh-keyscan -T 5 -t ed25519,rsa "$host" 2>/dev/null || true)"
  if [ -z "$keys" ]; then
    echo "ОШИБКА: не удалось получить SSH host key у $host (машина выключена?)" >&2
    failed=1
    continue
  fi

  printf '%s\n' "$keys" >> "$KNOWN_HOSTS"
  fp="$(printf '%s\n' "$keys" | head -1 | awk '{print $2" "$3}' | cut -c1-40)"
  echo "OK   $host  ($fp…)"
done

echo
echo "known_hosts: $KNOWN_HOSTS"
grep -c . "$KNOWN_HOSTS" | sed 's/^/строк в файле: /'
exit "$failed"
