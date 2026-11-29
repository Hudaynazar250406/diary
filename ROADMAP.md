# ЛР6 — Continuous Delivery и проверка релиза

Состояние: реализовано в ветке `feature/lab6-cd`, проверено локально (`make verify`).

- [x] Добавить endpoint `/version` и тесты приложения
- [x] Подготовить production-like Compose без `build` на сервере
- [x] Добавить deploy, smoke-check и rollback скрипты
- [x] Настроить GitLab pipeline: publish → manual deploy → post-deploy verify
- [x] Ограничить конкурентные deploy через `resource_group`
- [x] Описать переменные, запуск и демонстрационные сценарии
- [x] Запустить локальные тесты и статические проверки

## Что осталось вне репозитория

- [ ] Целевой pre-production сервер, registry и SSH-пользователь pipeline —
      внешние зависимости, проверяются только фактическим запуском на защите
      (см. `reports/LR6.md`, раздел «Проверка и ограничения»).
