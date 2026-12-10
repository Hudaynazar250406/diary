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
| `/opt/studenttrack/deploy/upstream.conf` | **обязателен** (монтируется в nginx) | есть, `set $upstream "web-blue"` |
| `/opt/studenttrack/.active-color` | создаётся первым деплоем | есть (`blue`) |
| `/etc/studenttrack/preprod.env` | `0600 test:test`, без секретов в git | да |
| `/opt/studenttrack/docker-compose.deploy.yml` | **не должен существовать** (легаси) | удалён |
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

**P0-1. Registry — устранено.**
Причин было две: storage на `.22` пуст, а сертификат registry выписан без SAN
(`CN=192.168.56.22`), поэтому Docker отказывался ему доверять и все продолжали
ходить в старый `.1:5050` через `insecure-registries`.
*Сделано:* сертификат перевыпущен с `subjectAltName=IP:192.168.56.22`, CA разложен
в `/etc/docker/certs.d/192.168.56.22:5050/ca.crt` на runner и preprod,
`insecure-registries` убран, образы `diary` / `diary-nginx` залиты в `.22`.
`docker login`, `pull` по digest и `push` работают.

**P0-2. Blue-green — устранено, проверено на стенде.**
Легаси-раскладка снята, `deploy/upstream.conf` и `.active-color` созданы.
Проверка 04.12: деплой `release-20` в слот green → smoke passed → переключение;
откат на blue (`release-19`) → smoke passed. Проба доступности во время
переключений: 271/272 и 80/81 ответов 200, единственный сбой — около 200 мс
в момент `nginx -s reload`.
Отдельно исправлено: `upstream.conf` монтировался в `conf.d`, а базовый nginx
подключает `conf.d` на уровне `http`, где директива `set` запрещена — nginx
уходил в crash-loop. Теперь файл лежит в `/etc/nginx/upstream.conf` и
включается из `location`.

**P0-3. Docker Hub — частично.**
`pull_policy` переключён на `if-not-present`, DNS `8.8.8.8`/`1.1.1.1` в netplan.
Осталось предзагрузить на runner `docker:29.10.1-dind`, `gitleaks`, `trivy`:
без этого job'ы, которым нужен свежий образ, по-прежнему зависят от внешней сети.

**P1-4. `concurrent = 1` — оставлено осознанно (2 слота проверены и откатаны).**
Единственный слот занимал зависший `container-check`, pipeline #9 стоял целиком;
проблема была не в числе слотов, а в зависшем job'е.
*Проверено:* `runner_concurrent: 2` (VM раннера 6 ГБ / 4 vCPU) → load average
на раннере ~52, job'ы замедляются в 4-7 раз (deps-check 100 → 635 с,
container-check 358 → 847 с), пайплайн не ускоряется. Поэтому в
`inventory/preproduction/hosts.yml` оставлен **1 слот**, а `pull_policy`
(`if-not-present`) роль задаёт сама. Итог: предсказуемый прогон ~35 минут.

**P0-4. GitLab уходил в 502/timeout под нагрузкой CI — устранено.**
Симптом: во время прогона `/-/health` и `/api/v4` отдавали 502 либо не
отвечали десятками секунд, job'ы ждали API. Причина — профиль omnibus по
умолчанию на VM 2 vCPU / 6 ГБ: 4 тяжёлых процесса puma (~4 ГБ RSS), sidekiq
с 25 потоками, плюс полный мониторинг (prometheus, alertmanager,
gitlab/postgres/redis-exporter). Свободной памяти оставалось < 1.5 ГБ.
*Сделано:*
- VM `lab7-gitlab` → **8 ГБ / 4 vCPU** (задаётся при создании VM:
  `scripts/vbox/create_vm.ps1 -MemoryMb 8192 -CpuCount 4`);
- в `ansible/roles/gitlab/templates/docker-compose.gitlab.yml.j2` задано
  `puma['worker_processes']=2`, `puma['min/max_threads']=2/4`,
  `sidekiq['concurrency']=4`, `prometheus_monitoring['enable']=false`;
- применено через `ansible-playbook --limit gitlab` + пересоздание контейнера.
*Проверено:* в `gitlab-ctl status` больше нет prometheus/alertmanager и
экспортеров; free RAM ~3 ГБ вместо ~1.4; API отвечает 170–250 мс
(ранее — таймауты по 30–60 с и 502). Pipeline #27 (`f1676d5`) — success,
все 17 автоматических job'ов зелёные.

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
| `runner_concurrent` | `2` (1 блокировал очередь) | `group_vars/all.yml` |
| `studenttrack_image_repository` | `192.168.56.22:5050/diary` | `group_vars/all.yml` |
| `studenttrack_image_tag` | `release-18` (CI перекрывает через `--extra-vars`) | `inventory/preproduction/group_vars/app.yml` |
| `studenttrack_manage_firewall` | `false` (включать после проверки SSH) | `group_vars/all.yml` |
