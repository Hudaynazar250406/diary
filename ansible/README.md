# ЛР7: Ansible-инфраструктура StudentTrack

## Проверка без подключения к серверу

```bash
ansible-playbook -i ansible/inventory/dev ansible/site.yml --syntax-check
ansible-playbook -i ansible/inventory/dev ansible/site.yml --check --diff
```

Перед запуском установите зависимость роли:

```bash
ansible-galaxy collection install -r ansible/collections/requirements.yml
```

Секретный `{{ studenttrack_root }}/.env.deploy` создаётся отдельно через защищённую переменную/Ansible Vault; в Git хранится только `.env.deploy.example`. Для подготовки узла без запуска сервисов используется `studenttrack_deploy=false`. Для фактического deploy задайте `studenttrack_deploy=true`, а smoke-проверку включайте только после создания секретного env-файла (`studenttrack_run_smoke=true`). Firewall включается явно через `studenttrack_manage_firewall=true`; ошибка модуля не скрывается.


Повторный запуск должен быть идемпотентным: после первого применения `changed=0`, если целевое состояние не менялось.
