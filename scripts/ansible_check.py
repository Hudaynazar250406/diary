#!/usr/bin/env python3
"""Static checks for the LR7 Ansible infrastructure contract."""

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
ANSIBLE = ROOT / "ansible"
ROLE_NAMES = (
    "common",
    "users",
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
            ANSIBLE / "roles/studenttrack/templates/docker-compose.deploy.yml.j2",
            ANSIBLE / "roles/studenttrack/templates/env.deploy.example.j2",
        ]
    )
    missing = [str(path.relative_to(ROOT)) for path in required if not path.is_file()]
    if missing:
        raise SystemExit(f"Missing Ansible files: {', '.join(missing)}")

    site = (ANSIBLE / "site.yml").read_text(encoding="utf-8")
    for role in ROLE_NAMES:
        if f"role: {role}" not in site:
            raise SystemExit(f"Role is not wired into site.yml: {role}")

    tracked_text = "\n".join(path.read_text(encoding="utf-8") for path in required)
    # Хардкод секретов запрещён; ссылки на Vault/CI-переменные ({{ ... }}) — допустимы.
    for line in tracked_text.splitlines():
        is_secret_key = "password: " in line or "private_key: " in line
        if is_secret_key and "{{" not in line:
            raise SystemExit(f"Possible hardcoded secret: {line.strip()}")
    if "BEGIN OPENSSH PRIVATE KEY" in tracked_text:
        raise SystemExit("Private key material found in Ansible files")

    for forbidden_port in ("5432:5432", "2375:2375"):
        if forbidden_port in tracked_text:
            raise SystemExit(f"Forbidden exposed port in Ansible files: {forbidden_port}")

    print("Ansible role contract passed.")


if __name__ == "__main__":
    main()
