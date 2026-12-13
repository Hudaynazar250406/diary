#!/usr/bin/env python3
"""Static checks for the LR7 Ansible infrastructure contract."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ANSIBLE = ROOT / "ansible"
ROLE_NAMES = (
    "common",
    "users",
    "ssh",
    "docker",
    "firewall",
    "studenttrack",
    "smoke_check",
    # multi-VM архитектура: GitLab / отдельный registry / runner
    "gitlab",
    "registry",
    "runner",
)


def main():
    required = [
        ANSIBLE / "ansible.cfg",
        ANSIBLE / "site.yml",
        ANSIBLE / "collections/requirements.yml",
        ANSIBLE / "inventory/dev/hosts.yml",
        ANSIBLE / "inventory/preproduction/hosts.yml",
    ]
    required.extend(ANSIBLE / "roles" / role / "tasks/main.yml" for role in ROLE_NAMES)
    required.extend(
        [
            ANSIBLE / "roles/studenttrack/handlers/main.yml",
            ANSIBLE / "roles/studenttrack/templates/env.deploy.example.j2",
            ANSIBLE / "roles/studenttrack/templates/env.deploy.j2",
            ANSIBLE / "roles/studenttrack/templates/preprod.env.j2",
            # Окруженческие переменные: у каждого окружения собственный файл,
            # иначе один общий app.yml перетирает inventory второго окружения.
            ANSIBLE / "inventory/dev/group_vars/app.yml",
            ANSIBLE / "inventory/preproduction/group_vars/app.yml",
            # Контур выкатки: единственная раскладка compose и скрипты выпуска.
            ROOT / "deploy/docker-compose.deploy.yml",
            # Для upstream.conf проверяется шаблон, а не сам файл: рабочее
            # состояние переключателя в .gitignore, deploy.sh создаёт его при
            # первом запуске. В чистом клоне (CI) файла нет, и требование
            # исходника делало бы пайплайн красным всегда.
            ROOT / "deploy/upstream.conf.example",
            ROOT / "scripts/deploy.sh",
            ROOT / "scripts/rollback.sh",
        ]
    )
    missing = [str(path.relative_to(ROOT)) for path in required if not path.is_file()]
    if missing:
        raise SystemExit(f"Missing Ansible files: {', '.join(missing)}")

    # Шаблон должен задавать переменную $upstream — nginx подключает именно её.
    example = (ROOT / "deploy/upstream.conf.example").read_text(encoding="utf-8")
    if "set $upstream" not in example:
        raise SystemExit("deploy/upstream.conf.example должен задавать set $upstream")

    # Раскладка compose должна быть ровно одна: иначе Ansible поднимает один
    # набор сервисов, а CD выкатывает в другой (проверено на blue-green).
    all_vars = (ANSIBLE / "group_vars/all.yml").read_text(encoding="utf-8")
    if "studenttrack_compose_file: deploy/docker-compose.deploy.yml" not in all_vars:
        raise SystemExit("studenttrack_compose_file должен указывать на deploy/docker-compose.deploy.yml")

    site = (ANSIBLE / "site.yml").read_text(encoding="utf-8")
    for role in ROLE_NAMES:
        if f"role: {role}" not in site:
            raise SystemExit(f"Role is not wired into site.yml: {role}")

    tracked_text = "\n".join(path.read_text(encoding="utf-8") for path in required)
    # Хардкод секретов запрещён; ссылки на Vault/CI-переменные ({{ ... }}) — допустимы.
    #
    # Раньше проверка смотрела только строки с "password: " и пропускала ключи
    # вида gitlab_root_password — из-за этого пароль root GitLab лежал в Git
    # открытым текстом, а infra-check оставался зелёным. Теперь сканируются все
    # YAML Ansible, а ключ ловится по любому суффиксу (password/passwd/secret/
    # token/private_key).
    secret_key = re.compile(
        r"^\s*[\w.-]*(?:password|passwd|secret|token|private_key)[\w.-]*\s*:\s*(?P<value>.+?)\s*$",
        re.IGNORECASE,
    )
    bare_identifier = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
    yaml_files = sorted(
        p for p in ANSIBLE.rglob("*") if p.suffix in (".yml", ".yaml") and p.name != "secrets.yml"
    ) + sorted((ROOT / "deploy").glob("*.yml"))
    for path in yaml_files:
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if line.lstrip().startswith("#"):
                continue
            match = secret_key.match(line)
            if not match:
                continue
            raw = match.group("value").strip()
            quoted = len(raw) >= 2 and raw[0] == raw[-1] and raw[0] in "\"'"
            value = raw.strip("\"'")
            if not value or value in ("~", "null", "[]", "{}"):
                continue
            if value.startswith("{{"):  # ссылка на Vault/переменную
                continue
            if value.startswith("${"):  # подстановка compose/окружения
                continue
            if not quoted and bare_identifier.match(value):  # имя переменной без кавычек
                continue
            raise SystemExit(f"Possible hardcoded secret: {path.relative_to(ROOT)}:{lineno}: {line.strip()}")
    if "BEGIN OPENSSH PRIVATE KEY" in tracked_text:
        raise SystemExit("Private key material found in Ansible files")

    for forbidden_port in ("5432:5432", "2375:2375"):
        if forbidden_port in tracked_text:
            raise SystemExit(f"Forbidden exposed port in Ansible files: {forbidden_port}")

    _check_inventories()
    _check_playbooks_parse()
    _check_docker_source()

    print("Ansible role contract passed.")


# Инвентари: каждый play обращается к группе hosts, которая должна где-то
# существовать, иначе playbook молча пропускает всё («skipping: no hosts matched»).
# dev — одноплеевая локальная среда (только app), preproduction — multi-VM.
INVENTORY_GROUPS = {
    "dev": {"app"},
    # probe — демонстрационная VM: play в site.yml обращается к группе `probe`,
    # и без неё прогон молча показывал «skipping: no hosts matched».
    "preproduction": {"gitlab", "registry", "runner", "app", "probe"},
}

# Роль docker ставит официальный Docker CE. Пакеты Ubuntu (docker.io,
# docker-compose-v2) с ним конфликтуют, поэтому их не должно быть ни в одной
# роли: apt либо падал, либо подменял docker-ce пакетом Ubuntu, и следующий
# прогон снова его удалял (раскачка на каждом запуске).
CONFLICTING_DOCKER_PACKAGES = ("docker.io", "docker-compose-v2", "docker-compose")


def _files(pattern: str) -> list[Path]:
    return sorted(ANSIBLE.glob(pattern))


def _check_inventories() -> None:
    for env, expected in INVENTORY_GROUPS.items():
        hosts = ANSIBLE / "inventory" / env / "hosts.yml"
        text = hosts.read_text(encoding="utf-8")
        missing = [g for g in sorted(expected) if f"{g}:" not in text]
        if missing:
            raise SystemExit(f"{hosts.relative_to(ROOT)}: нет групп {', '.join(missing)}")


def _check_docker_source() -> None:
    """Единственный источник Docker — роль docker (официальный Docker CE).

    Проверка ловит регрессию: если кто-то снова добавит docker.io в список
    пакетов другой роли, apt начнёт ставить пакеты Ubuntu поверх docker-ce.
    """
    offenders: list[str] = []
    # Роль docker сама удаляет пакеты Ubuntu (state: absent) — это её работа.
    docker_role = ANSIBLE / "roles" / "docker"
    for path in sorted(ANSIBLE.rglob("*.yml")):
        if path.name == "secrets.yml" or docker_role in path.parents:
            continue
        for lineno, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            stripped = line.strip()
            if stripped.startswith("#"):
                continue
            for pkg in CONFLICTING_DOCKER_PACKAGES:
                # Элемент списка пакетов: "- docker.io" / "- docker-compose-v2"
                if stripped == f"- {pkg}":
                    offenders.append(f"{path.relative_to(ROOT)}:{lineno}: {stripped}")
    if offenders:
        raise SystemExit(
            "Пакеты Ubuntu-сборки Docker разрешены только в роли docker "
            "(удаление). Найдено:\n  " + "\n  ".join(offenders)
        )


def _check_playbooks_parse() -> None:
    """Разбирает плейбуки и роли как YAML, не раскрывая Vault.

    `ansible-playbook --syntax-check` для этого не годится: он загружает
    vars_files и требует расшифровать group_vars/secrets.yml, то есть
    vault-пароль в CI. Здесь проверяется структура (play -> hosts -> roles,
    наличие файла роли), чего достаточно для защиты от опечаток и битого YAML.
    """
    try:
        import yaml
    except ImportError:  # pragma: no cover - PyYAML ставится вместе с ansible-core
        print("PyYAML недоступен, проверка структуры плейбуков пропущена")
        return

    playbook_files = [ANSIBLE / "site.yml", ANSIBLE / "bootstrap.yml", *_files("playbooks/*.yml")]
    for path in playbook_files:
        if not path.is_file():
            continue
        try:
            plays = yaml.safe_load(path.read_text(encoding="utf-8"))
        except yaml.YAMLError as exc:
            raise SystemExit(f"{path.relative_to(ROOT)}: невалидный YAML: {exc}") from exc
        if not isinstance(plays, list):
            raise SystemExit(f"{path.relative_to(ROOT)}: плейбук должен быть списком play")
        for play in plays:
            if not isinstance(play, dict) or "hosts" not in play:
                raise SystemExit(f"{path.relative_to(ROOT)}: play без обязательного 'hosts'")
            for entry in play.get("roles") or []:
                role = entry.get("role") if isinstance(entry, dict) else entry
                if not role:
                    raise SystemExit(f"{path.relative_to(ROOT)}: запись роли без имени")
                if not (ANSIBLE / "roles" / role / "tasks/main.yml").is_file():
                    raise SystemExit(f"{path.relative_to(ROOT)}: play ссылается на отсутствующую роль '{role}'")


if __name__ == "__main__":
    main()
