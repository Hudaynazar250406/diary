# Регламент для агентов — проект StudentTrack / ЛР6–ЛР7

Назначение: исключить разногласия и переделки. Это проверенные правила,
а не пожелания. Если правило нарушено — сначала прочитай этот файл, потом действуй.

Статус на 2026-12-05: пайплайн #28 — полный зелёный (17 success, 1 manual).

## 1. Где что находится

- Репозиторий: `C:/Users/User/Desktop/DEVOPS/diary`, ветка `feature/lab7-multi-vm`.
- GitLab — **в Docker на хосте, НЕ в VM**. Адрес `http://192.168.56.1:8929`.
- Compose: `C:/Users/User/Desktop/DEVOPS/migration/docker-compose.gitlab.yml`.
- Данные: `migration/gitlab-srv/{config,data,logs}` (перенесены из VM `/srv/gitlab`).
- SSH-клон: `ssh://git@192.168.56.1:2224/root/diary.git`.
- VM (VirtualBox, headless):
  - `lab7-runner` `192.168.56.21` — GitLab Runner, docker executor, 4 vCPU / 6 ГБ
  - `lab7-registry` `192.168.56.22:5050` — registry:2, TLS + htpasswd
  - `lab7-preprod` `192.168.56.23:8080` — приложение
  - `lab7-gitlab` — выключена, оставлена как резерв. Не включать без нужды:
    она займёт 6 ГБ и вернёт старую проблему.
- SSH-ключ для VM: `~/.ssh/studenttrack-preprod/ci_deploy_ed25519`,
  пользователь `test` (внутри контейнеров — sudo без пароля).

## 2. Корневая причина всех зависаний (найдена, доказана логом)

```
NEM: NEMR3Init: Snail execution mode is active!
HM:  HMR3Init: Attempting fall back to NEM: AMD-V is not available
VBS status: 2 (running)   # Credential Guard + HVCI
```

VBS держит AMD-V, VirtualBox работает в программной эмуляции («snail mode»).
Любая VM под ней тормозит в разы: load 37–46 при 4 vCPU, SSH рвётся по таймауту.

Что помогло (все четыре обязательны):

1. GitLab вынесен из VM в Docker — минус 6 ГБ гостя и самый тяжёлый сервис.
2. `paravirtprovider=kvm` + `hpet=on` для VM: kvm-clock появился в госте,
   14-секундные заморозки таймера ушли.
3. IPv6 отключён на runner (`/etc/sysctl.d/99-disable-ipv6.conf`).
   DNS отдавал AAAA первым, IPv6 не работал → Docker висел по 30 с на каждом
   pull, coverage шёл 43 минуты и падал. После отключения: coverage 347 с,
   secret-detection 46 с, unit-tests 151 с.
4. Артефакты/upload/LFS/registry — на нативных Docker-volume, не на
   Windows-bind-mount: CarrierWave делает chmod, на NTFS он падает
   (Errno::ENOENT → HTTP 500 при загрузке артефактов).

## 3. Главные правила работы со стендом

- Не верь чужому отчёту и своему предыдущему выводу. Проверяй фактами:
  `curl /health`, `curl /version`, `docker ps`, API GitLab.
- Никогда не делай `poweroff` VM во время активных job'ов. Это создаёт
  зомби-job'ы. Только `acpipowerbutton`, ожидание `VMState="poweroff"`.
  Если ACPI не сработал 2 минуты — гость завис, тогда `poweroff` допустим.
- Перед перезапуском раннера: отмени пайплайны через API, почисти
  `docker rm -f $(docker ps -aq)`, затем перезапуск.
- GitLab API — только по OAuth-токену:
  `POST /oauth/token` (`grant_type=password`) → `Authorization: Bearer ...`.
- Не держи несколько пайплайнов одновременно. `concurrent=3` и общая
  очередь легко превращают это в «ничего не идёт».
- Push — только по SSH на порт 2224. HTTP-push ломается на сжатии
  (`invalid stored block lengths`), не трать на него время.

## 4. Известные ловушки (уже исправлены — не откатывать!)

| Ловушка | Правило |
|---|---|
| opensshd в контейнере | На Windows-томе права 0777 → `sshd: no hostkeys available`. Использовать `gitlab_sshd['enable']=true` (ключи в нативном томе) |
| Gitaly `ignore_gitconfig = true` | Обычный gitconfig не читается → push падает на dubious ownership. Задавать `gitaly['configuration'] = { git: { config: [{key: "safe.directory", value: "*"}] } }` |
| Порт SSH `2224:22` | `gitlab_sshd` слушает 2222, не 22. Маппинг обязан быть `2224:2222` |
| IPv6 на runner | DNS отдаёт AAAA, IPv6 мёртв → Docker висит на pull. Держать `disable_ipv6=1` |
| `nginx/Dockerfile` без `/etc/nginx/upstream.conf` | Файл обязан быть в образе + `RUN nginx -t` |
| `include` внутри `conf.d` | Базовый nginx подключает `conf.d` на уровне `http`, где `set` запрещён → crash-loop. Include только внутри `location` |
| `deploy/upstream.conf` в `.gitignore` | Проверки обязаны требовать `deploy/upstream.conf.example`, не рантайм-файл |
| `docker compose` интерполирует весь файл | `IMAGE_TAG`/`APP_VERSION` нужны даже для `compose exec`; брать из `.color-<slot>-tag` |
| YAML `- echo "...: dev"` | Незакавыченный `:` превращает строку в dict → GitLab отвергает конфиг |
| `ansible-playbook --syntax-check` | Требует Vault-пароль. В CI — только структурная проверка `ansible_check.py` |
| DinD в `default` | Lint-job'ы обязаны объявлять `services: []` |
| Registry TLS | SAN `IP:192.168.56.22`; CA разложен на клиентах; `insecure-registries` убран |
| Тестовая БД в CI | `connect_timeout=5` мало: psycopg отдаёт `ConnectionTimeout`. В `TestConfig` — 60 с + `pool_pre_ping` |
| Trivy через DinD | У DinD пустой кэш образов: образ Trivy тянулся заново ~11 мин из 12. `image-scan` работает образом самого job'а (`image: aquasec/trivy`, `entrypoint: [""]`), база — в `/trivy-cache` (volume раннера `/opt/trivy-cache:/trivy-cache`). Итог: 736с → 153с |
| `docker load ci-python.tar` | Решено в #31. `prepare-ci-image` пушит образ в `192.168.56.22:5050`, `.python-job` делает `docker pull`. Артефакт `ci-python.tar.gz` больше не создаётся. sast 857с → 40с, image-scan → 32с. Не возвращать tar-схему |

## 5. Коммиты и проверки перед push

```bash
bash scripts/check_critical_files.sh
PYTHONUTF8=1 <python> scripts/ansible_check.py
<python> -m ruff format --check app tests scripts run.py
```

Сообщения: `fix(ci):`, `fix(cd):`, `docs(lr7):` — по типу изменения.

Push:

```bash
export GIT_SSH_COMMAND="ssh -i ~/.ssh/studenttrack-preprod/ci_deploy_ed25519 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
git push ssh://git@192.168.56.1:2224/root/diary.git HEAD:feature/lab7-multi-vm
```

## 6. Текущее состояние (проверить перед действиями)

- Пайплайн #28 (коммит `e636f5f`) — success: 17 success, 1 manual.
- Registry: образы `diary`, `diary-nginx` (`release-18/19/20`).
- Runner: `concurrent=3`, `request_concurrency=4`, `pull_policy=if-not-present`.
- Данные GitLab: 2 пользователя, проект `root/diary`, 1 SSH-ключ `host-deploy`.
- Бэкап исходной VM: `migration/gitlab-core.tar.gz` (113 МБ) — не удалять.

## 7. Как работать вдвоём

- Один агент = одна зона ответственности. Не править одновременно
  `.gitlab-ci.yml`, `scripts/` и VM.
- Перед началом: прочитать этот файл, `git status`, `git log --oneline -5`.
- После изменения: прогнать проверки §5, закоммитить, сообщить другому
  агенту хеш коммита.
- Если результат отличается от ожидаемого — сначала trace job'а
  (`GET /api/v4/projects/1/jobs/<id>/trace`), потом гипотеза, потом правка.
- Не менять адрес GitLab, порт SSH и схему томов без согласования —
  это ломает runner и весь CI.

---

## ⚠️ Актуализация фактов (проверено 2026-12-10, по правилу §3)

При проверке стенда обнаружено, что **§1 и §6 устарели**. Фактическое состояние:

| Регламент говорит | Факт 2026-12-10 |
|---|---|
| GitLab в Docker на `192.168.56.1:8929` | Docker Desktop выключен, `.1:8929` не отвечает |
| `lab7-gitlab` выключена | `lab7-gitlab` **запущена**, GitLab отвечает на `http://192.168.56.20:8929` (200) |
| SSH-клон `ssh://git@192.168.56.1:2224` | remotes `docker` и `gitlab` = `http://192.168.56.20:8929/root/diary.git` |
| Пайплайн #28 (`e636f5f`) | HEAD `49f97df`, в коммитах упоминается зелёный **#48** |
| `lab7-runner` 4 vCPU / 6 ГБ | VM запущена (проверить `VBoxManage showvminfo`) |

Все 4 VM запущены: `lab7-gitlab`, `lab7-registry`, `lab7-runner`, `lab7-preprod`.
Перед действиями — решить: привести стенд к регламенту (GitLab в Docker `.1`)
**или** обновить §1/§6 под фактическую схему (GitLab в VM `.20`). Без согласования
адрес GitLab не менять (§7).
