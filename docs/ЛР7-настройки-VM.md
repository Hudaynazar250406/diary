# ЛР7 — настройки виртуальных машин: факт и требование

Снято с работающего стенда 03.12.2026 (`VirtualBox`, host-only сеть 192.168.56.0/24).
Документ фиксирует **что реально настроено** и **что должно быть**, чтобы стенд
соответствовал плейбукам и CI. Расхождения — в разделе 4.

## 1. Топология (фактическая)

| VM | IP | ОС | RAM / vCPU | Диск | Роль | Состояние |
|---|---|---|---|---|---|---|
| `lab7-gitlab` | 192.168.56.20 | Ubuntu 26.04.1 LTS | 5409 МБ / 1 | 25 ГБ (16 ГБ занято) | GitLab CE в Docker | healthy |
| `lab7-runner` | 192.168.56.21 | Ubuntu 26.04.1 LTS | 956 МБ / 1 | 25 ГБ (12 ГБ) | GitLab Runner | online |
| `lab7-registry` | 192.168.56.22 | Ubuntu 26.04.1 LTS | 956 МБ / 1 | 25 ГБ (8.6 ГБ) | registry:2 + TLS + htpasswd | up, storage пуст |
| `lab7-preprod` | 192.168.56.23 | Ubuntu 26.04.1 LTS | 956 МБ / 1 | 25 ГБ (8.5 ГБ) | цель CD | up, старая раскладка |
| `lab7-golden` | — | Ubuntu 26.04.1 LTS | 2048 МБ / 1 | — | шаблон для клонирования | poweroff |

Общее для всех: `enp0s3` — NAT (10.0.2.15/24), `enp0s8` — host-only (192.168.56.x/24),
Docker 29.1.3 + compose 2.40.3, пользователь `test` с `sudo` без пароля,
служебный `studenttrack` с `/usr/sbin/nologin`, ufw в состоянии `active`.

## 2. Что должно быть на каждом узле

### 2.1 Общее (роли `common`, `users`, `docker`)

| Параметр | Требование |
|---|---|
| Пользователь для Ansible/CD | `test`, `NOPASSWD:ALL`, ключ `ci_deploy_ed25519` в `authorized_keys` |
| Служебный пользователь | `studenttrack`, системный, `nologin`, без home |
| Пакеты | `ca-certificates`, `curl`, `docker.io`, `docker-compose-v2` |
| Docker | включён, `systemctl is-active docker` = `active` |
| `/etc/docker/daemon.json` | `{"insecure-registries":["192.168.56.22:5050"]}` — **один и тот же адрес на всех четырёх VM** |
| Firewall | `default deny incoming`, `allow outgoing`, `allow 22`, `allow <порт сервиса>` |

### 2.2 `lab7-gitlab` (192.168.56.20)

| Параметр | Значение |
|---|---|
| GitLab | контейнер `gitlab`, healthy, `/srv/gitlab/{config,data,logs,docker-compose.yml}` |
| `external_url` | `http://192.168.56.20:8929` |
| Порты | 8929 (HTTP), 2222 (SSH), 5050 (registry) |
| RAM | ≥ 4 ГБ (факт 5.4 ГБ — ок) |
| Registry | встроенный на 5050 **либо** отключён, если используется отдельный `lab7-registry` — сейчас включены оба, это надо зафиксировать в отчёте |

### 2.3 `lab7-registry` (192.168.56.22)

| Параметр | Значение |
|---|---|
| Образ | `registry@sha256:a3d8aaa63ed8…` |
| Порты | `5050:5000` |
| TLS | `/srv/registry/certs/domain.crt`, `domain.key` |
| Auth | `htpasswd`, `/srv/registry/auth/htpasswd`, пользователь `ci` |
| Storage | `/srv/registry/data` → `/var/lib/registry` |
| Содержимое | **должно быть**: `diary`, `diary-nginx`, `library/postgres` |

### 2.4 `lab7-runner` (192.168.56.21)

| Параметр | Требование | Факт |
|---|---|---|
| Executor | `docker`, `privileged = true` | да |
| Тег | `lab5-python` | да |
| `concurrent` | ≥ 2 | **1** |
| `pull_policy` | `if-not-present` | **`always`** |
| Volumes | `/certs/client`, `/cache` | да |
| DNS | 8.8.8.8 / 1.1.1.1 | да (был 192.168.1.1 — из-за него падали pull'ы) |
| Предзагруженные образы | `docker:29.10.1-cli`, `docker:29.10.1-dind`, `gitleaks`, `trivy`, `postgres:16-alpine` | частично |

### 2.5 `lab7-preprod` (192.168.56.23)

| Параметр | Требование | Факт |
|---|---|---|
| `/opt/studenttrack/scripts` | из репозитория, `test:test` | да |
| `/opt/studenttrack/deploy/docker-compose.deploy.yml` | blue-green раскладка | да |
| `/opt/studenttrack/deploy/upstream.conf` | **обязателен** (монтируется в nginx) | **отсутствует** |
| `/opt/studenttrack/.active-color` | создаётся первым деплоем | **отсутствует** |
| `/etc/studenttrack/preprod.env` | `0600 test:test`, без секретов в git | да |
| `/opt/studenttrack/docker-compose.deploy.yml` | **не должен существовать** (легаси) | **существует** |
| ufw | `allow 22`, `allow 8080` | active |

## 3. Команды проверки (для защиты)

```bash
# доступность и версия приложения
curl -s http://192.168.56.23:8080/health
curl -s http://192.168.56.23:8080/version   # commit + digest + release

# GitLab и registry
curl -s -o /dev/null -w '%{http_code}\n' http://192.168.56.20:8929/users/sign_in
curl -k -u ci:<пароль> https://192.168.56.22:5050/v2/_catalog

# на любом узле
cat /etc/docker/daemon.json
sudo ufw status verbose
sudo ss -tlnp | grep -E ':(22|8080|8929|5050)\b'

# на runner
sudo gitlab-runner list
sudo grep -E 'concurrent|pull_policy|privileged|tag' /etc/gitlab-runner/config.toml

# на preprod — состояние blue-green
cat /opt/studenttrack/.active-color
cat /opt/studenttrack/deploy/upstream.conf
sudo docker ps --format '{{.Names}}\t{{.Image}}\t{{.Status}}'
```

## 4. Расхождения (по приоритету)

**P0-1. Registry разъехался на два адреса.**
Образы приложения лежат в `192.168.56.1:5050` (проброс порта с хоста), CI публикует
в `192.168.56.22:5050`, а storage на `.22` **пуст**. На `preprod` в `daemon.json`
разрешён `.22`, но контейнеры запущены из `.1`. Следующий `publish` уйдёт в пустой
registry, и `deploy` не сможет притянуть образ.
*Исправление:* выбрать один адрес (по документации — `.22`), зеркалировать туда
`diary`, `diary-nginx`, `library/postgres`, прописать `.22:5050` в
`insecure-registries` на всех VM и в `deploy/.env.deploy`.

**P0-2. Blue-green ни разу не выкатывался.**
На `preprod` работают `studenttrack-release-web-1`, `-web-2`, `-nginx-1`, `-db-1` —
это старая однослотовая раскладка. Файла `deploy/upstream.conf` нет, `.active-color`
нет, в корне остался легаси `docker-compose.deploy.yml` (тот самый шаблон роли,
который удалён из репозитория).
*Исправление:* роль уже удаляет легаси-файл; после прогона выполнить первый
`scripts/deploy.sh <tag>` — он создаст `upstream.conf` и `.active-color`.

**P0-3. Runner не имеет стабильного доступа к Docker Hub.**
`secret-detection` упал на `lookup registry-1.docker.io on 192.168.1.1:53: i/o timeout`,
`unit-tests` — на pull `docker:29.10.1-dind`. При `pull_policy = always` это
повторяется каждый job.
*Исправление:* `pull_policy = "if-not-present"`, DNS 8.8.8.8/1.1.1.1, предзагрузить
образы на runner (или зеркалировать в локальный registry).

**P1-4. `concurrent = 1` блокирует очередь.**
Pipeline #9 (`feature/lab7-multi-vm`) целиком в `pending`, потому что единственный
слот занят `container-check` из pipeline #5, который висит с 19:10.
*Исправление:* `concurrent = 2…4` и явный `timeout:` у `container-check`.

**P1-5. GitLab перезапускался во время прогона.**
`coverage` упал не по коду: `dial tcp 192.168.56.20:8929: connect: connection refused`
при выгрузке артефактов.
*Исправление:* не перезапускать GitLab во время пайплайна; для таких сбоев
`retry: when: runner_system_failure`.

## 5. Соответствие переменным Ansible

| Переменная | Значение | Файл |
|---|---|---|
| `gitlab_external_url` | `http://192.168.56.20:8929` | `group_vars/all.yml` |
| `registry_hostname` / `registry_port` | `192.168.56.22` / `5050` | `group_vars/all.yml` |
| `runner_tag` | `lab5-python` | `group_vars/all.yml` |
| `runner_concurrent` | `1` (поднять до 2) | `group_vars/all.yml` |
| `studenttrack_image_repository` | `192.168.56.22:5050/diary` | `group_vars/all.yml` |
| `studenttrack_image_tag` | `release-18` (CI перекрывает через `--extra-vars`) | `inventory/preproduction/group_vars/app.yml` |
| `studenttrack_manage_firewall` | `false` (включать после проверки SSH) | `group_vars/all.yml` |
