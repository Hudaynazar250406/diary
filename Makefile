.PHONY: setup run test quality format-check sast deps-check audit health verify coverage mutation
.PHONY: migrate backup restore up down dev-db container-check release-checks validate-ci ci-vars
.PHONY: migrate-check backup-check
.PHONY: observability-check observability-up observability-down

PYTHON ?= python
# Тесты идут против одной общей тестовой БД PostgreSQL, поэтому параллельные
# воркеры pytest-xdist мешали бы друг другу (усечение таблиц). Прогон
# последовательный; ускорение достигается тем, что схема создаётся один раз.
PYTEST_ARGS ?= -v -n 0

setup:
	@echo "Installing project dependencies..."
	$(PYTHON) -m pip install -r requirements.txt
	@echo "Setup completed."

run:
	@echo "Starting StudentTrack..."
	$(PYTHON) run.py

test:
	@echo "Running tests..."
	$(PYTHON) -m pytest $(PYTEST_ARGS) --junitxml=reports/out/junit.xml
	@echo "Tests completed successfully."

quality:
	@echo "Running Flake8..."
	$(PYTHON) -m flake8 --config=setup.cfg app tests run.py scripts
	@echo "Quality check completed successfully."

format-check:
	@echo "Checking formatting (ruff format --check)..."
	$(PYTHON) -m ruff format --check app tests scripts run.py
	@echo "Formatting check completed successfully."

sast:
	@echo "Running SAST (bandit)..."
	$(PYTHON) -m bandit -r app scripts run.py
	@echo "SAST completed successfully."

deps-check:
	@echo "Checking dependency version alignment..."
	$(PYTHON) scripts/check_deps.py
	@echo "Dependency check completed successfully."

# Dependency Scanning: известные уязвимости в закреплённых зависимостях.
# Требует доступа к индексу пакетов (в CI он есть).
audit:
	@echo "Scanning dependencies for known vulnerabilities (pip-audit)..."
	$(PYTHON) -m pip_audit --requirement requirements.txt --format=columns
	@echo "Dependency scan completed successfully."

health:
	$(PYTHON) scripts/verify.py

coverage:
	@echo "Running coverage..."
	$(PYTHON) -m pytest --cov=app --cov-report=term-missing \
		--cov-report=xml:reports/out/coverage.xml --cov-fail-under=80 -q -n 0
	@echo "Coverage check completed successfully."

mutation:
	@echo "Running mutation tests (pytest-gremlins)..."
	$(PYTHON) -m pytest --gremlins
	@echo "Mutation testing completed."

# Полный локальный контур: ровно те же команды вызываются в CI.
verify: deps-check quality format-check sast audit test coverage migrate-check observability-check health
	@echo "Full verification completed successfully."

# Проверка конфигурации наблюдаемости (ЛР8): метрики, алерты, дашборд, секреты.
observability-check:
	@echo "Checking observability configuration..."
	$(PYTHON) scripts/observability_check.py
	@echo "Observability check completed successfully."

# Поднять стек наблюдаемости (Prometheus + Grafana + node-exporter).
observability-up:
	@test -f .env.observability || { echo "Нет .env.observability: cp .env.observability.example .env.observability"; exit 1; }
	docker compose --env-file .env.observability -f docker-compose.observability.yml up -d
	@echo "Prometheus: http://localhost:$${PROMETHEUS_PORT:-9090}"
	@echo "Grafana:    http://localhost:$${GRAFANA_PORT:-3000}"

observability-down:
	docker compose --env-file .env.observability -f docker-compose.observability.yml down

migrate:
	@echo "Applying migrations in container..."
	docker compose exec -T --index 1 web python -m flask --app run db upgrade
	@echo "Migrations applied."

# Проверка миграций на чистой БД и на БД с данными (пункты 4-5 структуры CI).
migrate-check:
	@echo "Checking migrations on clean and populated database..."
	$(PYTHON) scripts/migrate_check.py
	@echo "Migration check completed successfully."

# Проверка цикла backup -> повреждение -> restore (пункт 6 структуры CI).
backup-check:
	@echo "Checking backup/corruption/restore cycle..."
	sh scripts/backup_check.sh
	@echo "Backup/restore check completed successfully."

backup:
	@echo "Backing up DB..."
	$(PYTHON) scripts/backup.py

restore:
	@echo "Restoring DB..."
	$(PYTHON) scripts/restore.py

up:
	docker compose up -d --scale web=2

down:
	docker compose down

dev-db:
	@echo "Starting dev DB with published port 5432 (local development)..."
	docker compose -f docker-compose.yml -f docker-compose.dev.yml up -d db

container-check:
	@echo "Running container environment checks..."
	$(PYTHON) scripts/container_check.py
	@echo "Container check completed successfully."

release-checks:
	@echo "Running release rejection scenarios..."
	bash scripts/release_checks.sh

# Валидация .gitlab-ci.yml через GitLab API (нужен GITLAB_TOKEN).
validate-ci:
	@echo "Validating .gitlab-ci.yml via GitLab API..."
	bash scripts/ci_validate.sh
	@echo "CI config is valid."

# Загрузка CI/CD-переменных из .ci-vars.env в GitLab (нужен GITLAB_TOKEN).
ci-vars:
	@echo "Uploading CI/CD variables from .ci-vars.env..."
	bash scripts/ci_set_vars.sh
	@echo "CI variables uploaded."
