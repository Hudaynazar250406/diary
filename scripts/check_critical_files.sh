#!/usr/bin/env bash
set -euo pipefail

critical_files=(
  Makefile
  Dockerfile
  docker-compose.yml
  .dockerignore
  setup.cfg
  .gitlab-ci.yml
  CODEOWNERS
)
for file in "${critical_files[@]}"; do
  test -f "$file" || { echo "Missing critical file: $file" >&2; exit 1; }
done

# Защита приёмочных тестов: их удаление или массовое отключение не должно
# проходить незаметно (требование ЛР5, п.13 и п.15).
test_modules=$(find tests -maxdepth 1 -name 'test_*.py' | wc -l | tr -d ' ')
if [ "$test_modules" -lt 10 ]; then
  echo "Too few test modules: $test_modules (expected >= 10)" >&2
  exit 1
fi

if grep -rEll --include='*.py' 'pytest\.mark\.skip|@unittest\.skip' tests >/dev/null 2>&1; then
  echo "Skipped tests are forbidden: remove skip markers" >&2
  exit 1
fi

ci_file=.gitlab-ci.yml
for required in \
  'DOCKER_HOST: tcp://docker:2375' \
  'services:' \
  'name: local/dind:28' \
  'gitleaks:' \
  'pip-audit:' \
  'trivy-fs:' \
  'trivy-image:' \
  'CI_REGISTRY_IMAGE'; do
  grep -Fq "$required" "$ci_file" || {
    echo "Missing CI guard: $required" >&2
    exit 1
  }
done

if grep -Eq 'docker\.sock|DOCKER_HOST: unix://' "$ci_file"; then
  echo "Host Docker socket is forbidden in CI" >&2
  exit 1
fi

if ! grep -Fq 'needs:' "$ci_file" || ! grep -Fq 'docker push' "$ci_file"; then
  echo "CI dependency or publish guard is missing" >&2
  exit 1
fi

if git ls-files --error-unmatch .env >/dev/null 2>&1; then
  echo ".env must not be tracked" >&2
  exit 1
fi

if git grep -nE "(SECRET_KEY|PASSWORD|TOKEN|API_KEY)[[:space:]]*=[[:space:]]*['\"][^$'\"][^'\"]{15,}['\"]" -- ':!*.lock' ':!requirements*.txt' ':!scripts/check_critical_files.sh' ':!.env.example' >/dev/null; then
  echo "Possible hard-coded secret detected" >&2
  exit 1
fi

echo "Critical files and CI DinD guard checks passed."
