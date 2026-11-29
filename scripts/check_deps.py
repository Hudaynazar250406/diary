"""Проверка согласованности версий зависимостей (make deps-check).

Зачем: тесты и линтеры должны работать на тех же версиях пакетов, что
поставляются в образе. Иначе проверяется не то, что разворачивается.

Правила:
1. requirements.txt подключает runtime-набор из requirements-prod.lock.
2. Каждая строка requirements-prod.lock закреплена точной версией (==).
3. Если пакет объявлен и в requirements.txt, и в requirements-prod.lock,
   версии обязаны совпадать.
"""

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEV_FILE = ROOT / "requirements.txt"
PROD_FILE = ROOT / "requirements-prod.lock"

REQUIREMENT_RE = re.compile(r"^(?P<name>[A-Za-z0-9_.\-]+)(\[[^\]]+\])?==(?P<version>[^\s;#]+)")


def parse_pins(path):
    """Вернуть {имя_пакета: версия} для строк с точным пином."""
    pins = {}
    for raw_line in path.read_text(encoding="utf-8").splitlines():
        line = raw_line.split("#", 1)[0].strip()
        if not line or line.startswith("-"):
            continue
        match = REQUIREMENT_RE.match(line)
        if match:
            pins[match.group("name").lower()] = match.group("version")
    return pins


def main():
    failures = []

    if not DEV_FILE.exists() or not PROD_FILE.exists():
        print("requirements.txt или requirements-prod.lock отсутствует", file=sys.stderr)
        return 1

    dev_text = DEV_FILE.read_text(encoding="utf-8")
    if "-r requirements-prod.lock" not in dev_text:
        failures.append("requirements.txt должен подключать runtime-набор строкой '-r requirements-prod.lock'")

    prod_lines = [line.split("#", 1)[0].strip() for line in PROD_FILE.read_text(encoding="utf-8").splitlines()]
    prod_lines = [line for line in prod_lines if line]

    unpinned = [line for line in prod_lines if not REQUIREMENT_RE.match(line)]
    if unpinned:
        failures.append("в requirements-prod.lock есть незакреплённые строки: " + ", ".join(unpinned))

    prod_pins = parse_pins(PROD_FILE)
    dev_pins = parse_pins(DEV_FILE)

    for name, dev_version in sorted(dev_pins.items()):
        prod_version = prod_pins.get(name)
        if prod_version is not None and prod_version != dev_version:
            failures.append(
                f"версия {name} расходится: requirements.txt={dev_version}, requirements-prod.lock={prod_version}"
            )

    print(f"Пакетов в requirements-prod.lock: {len(prod_pins)}")
    print(f"Дополнительных инструментов в requirements.txt: {len(dev_pins)}")

    if failures:
        print("ПРОВЕРКА НЕ ПРОЙДЕНА:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1

    print("Версии зависимостей согласованы.")
    return 0


if __name__ == "__main__":
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    sys.exit(main())
