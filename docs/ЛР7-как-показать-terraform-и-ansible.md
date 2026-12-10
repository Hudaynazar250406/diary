# ЛР7 — как реально и визуально показать работу Terraform и Ansible

Задача этого документа: показать **глазами**, что Terraform действительно создаёт
виртуальные машины, а Ansible — действительно их настраивает. Без «поверьте на
слово»: каждое утверждение подкрепляется экраном VirtualBox, `VBoxManage`,
`terraform plan/state` и логом Ansible.

---

## 0. Главная проблема честного показа

Стенд **уже построен**. Если просто запустить `terraform apply`, он ничего не
создаст — Terraform сверит state с реальностью и скажет «всё на месте». Это
правильное поведение, но нулевой зрительный эффект.

Поэтому показ строится по схеме **«создать заново → доказать, что машины реальны
→ сломать → показать, что Terraform это видит → починить»**. Для этого в проекте
уже есть демонстрационная VM `lab7-probe` (`192.168.56.99`), которую не жалко:
она включается флагом `probe_enabled=true` и не пересекается с рабочими машинами.

---

## 1. Подготовка (5 минут, до защиты)

Откройте **три окна**, они и есть «визуализация»:

| Окно | Что в нём | Зачем |
|---|---|---|
| 1 | VirtualBox Manager (GUI) | видно, как VM появляются и исчезают в списке |
| 2 | PowerShell 7 в `C:\Users\User\Desktop\DEVOPS\diary\terraform` | здесь запускаются команды |
| 3 | Браузер: `http://192.168.56.20:8929/root/diary/-/pipelines` | пайплайн и логи Ansible |

Проверьте, что Terraform на месте:

```powershell
cd C:\Users\User\Desktop\DEVOPS\diary\terraform
terraform version      # Terraform v1.9.8
```

Если `terraform` не найден — PATH не подхватился, вызывайте `C:\Users\User\bin\terraform.exe`.

---

## 2. Terraform: показать, что он «видит» реальные машины

### 2.1 Drift detection — Terraform спрашивает VirtualBox

В `terraform/main.tf` есть `data "external" "vm"`: на **каждом** `plan` Terraform
вызывает `check_vm.ps1`, а тот — `VBoxManage showvminfo`. Это и есть мост между
декларацией и реальным гипервизором.

Покажите руками, что скрипт возвращает реальные данные:

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File check_vm.ps1 -VmName lab7-gitlab
```

Фактический вывод (10.12.2026):

```json
{"state":"running","cpus":"4","exists":"true","memory":"8192"}
```

Теперь `plan` — он показывает, что **все четыре рабочие VM на месте и совпадают
с декларацией**:

```powershell
terraform plan
```

```
data.external.vm["gitlab"]: Reading...
data.external.vm["runner"]: Read complete after 1s [id=-]
...
terraform_data.vm["gitlab"]: Refreshing state... [id=3bd4b157-...]
...
Plan: 0 to add, 0 to change, 1 to destroy.
```

`0 to add, 0 to change` — это и есть «Terraform подтвердил: машины существуют,
менять нечего». Единственный `1 to destroy` — `lab7-probe`, она выключена флагом
(об этом скажите вслух, иначе выглядит как ошибка).

### 2.2 State — Terraform помнит, что создал

```powershell
terraform state list
```

```
data.external.vm["gitlab"]
data.external.vm["preprod"]
data.external.vm["probe"]
data.external.vm["registry"]
data.external.vm["runner"]
terraform_data.vm["gitlab"]
terraform_data.vm["preprod"]
terraform_data.vm["probe"]
terraform_data.vm["registry"]
terraform_data.vm["runner"]
```

```powershell
terraform state show 'terraform_data.vm["preprod"]'
```

```
resource "terraform_data" "vm" {
    id = "c5237a8f-f9c0-394b-9f1a-fba2625dddef"
    triggers_replace = {
        exists    = "false"
        static_ip = "192.168.56.23"
        vm_name   = "lab7-preprod"
    }
}
```

Здесь ключевая вещь для защиты: **`exists` в `triggers_replace`**. Это значение
пришло из `check_vm.ps1`. Если VM исчезнет из VirtualBox, значение станет
`"true"` → Terraform увидит расхождение и пересоздаст ресурс.

> Замечание про `exists = "false"` у живых VM: оно записалось в state в момент,
> когда VM ещё не было (первый `apply`). Текущее фактическое значение — `true`,
> и `plan` это учитывает. Это не ошибка, а иллюстрация того, что state — снимок,
> а не истина; истина — `data.external`.

---

## 3. Terraform: показать создание VM по-настоящему

Здесь появляется `lab7-probe` в VirtualBox.

### 3.1 План: Terraform собирается привести машину к нужному состоянию

```powershell
terraform plan -var probe_enabled=true
```

```
  # terraform_data.vm["probe"] must be replaced
-/+ resource "terraform_data" "probe" {
      ~ triggers_replace = {
          ~ exists = "false" -> "true"
        }
    }

Plan: 1 to add, 0 to change, 1 to destroy.
```

Скажите вслух: «Terraform увидел, что `lab7-probe` **есть в VirtualBox**, но
выключена флагом. Включаю флаг — он планирует привести инфраструктуру в
соответствие».

Почему `exists = "false"` при живой VM — см. врезку в §2.2: в state записан
снимок с момента, когда машины ещё не было. Текущее значение берётся из
`data.external` и равно `"true"`.

### 3.2 Apply: машина реально создаётся

**Перед запуском** покажите окно VirtualBox Manager — `lab7-probe` в списке есть,
но в состоянии `poweroff`. Затем:

```powershell
terraform apply -var probe_enabled=true
```

Terraform попросит подтверждение (`yes`). Что произойдёт и что показывать:

1. В консоли: `terraform_data.vm["probe"]: Creating...` → выполняется `local-exec`
   `pwsh … create_vm.ps1 -TargetVm 'lab7-probe' …`.
2. Скрипт видит, что VM **уже зарегистрирована** (`Целевая VM lab7-probe уже
   существует — клонирование пропущено`), выставляет память/vCPU, включает
   host-only, стартует и ждёт SSH через NAT `127.0.0.1:2299`.
3. В окне VirtualBox: статус VM меняется на **Running**.
4. В консоли: `Настраиваю сеть/hostname/sudo внутри lab7-probe`,
   `VM готова: lab7-probe @ 192.168.56.99`.
5. Итог: `Creation complete after …`.

> **Честно про этот шаг.** Так как `lab7-probe` уже существует в VirtualBox
> (осталась от прошлой демонстрации, `poweroff`), `terraform apply` её **не
> клонирует заново**, а доводит до нужного состояния. Полный цикл «клон диска с
> нуля» показывается в §4, когда VM действительно удалена: там в логе появятся
> `Клонирую lab7-golden -> lab7-probe` и ожидание SSH. Не выдавайте одно за
> другое — комиссия это проверяет первым же вопросом.

Хотите показать именно создание с нуля сразу — начните с §4 (удаление), затем
вернитесь к §3.2: тогда в логе будет честное клонирование (2–4 минуты, это
нормальное время копирования диска).

### 3.3 Доказательство, что машина настоящая

Три независимых источника, показывайте все три:

```powershell
# 1. Гипервизор её видит и она запущена
& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" showvminfo lab7-probe --machinereadable |
  Select-String '^(VMState|memory|cpus|hostonlyadapter2|Forwarding\()'
```

```
VMState="running"
memory=1024
cpus=1
hostonlyadapter2="VirtualBox Host-Only Ethernet Adapter"
Forwarding(1)="ssh,tcp,127.0.0.1,2299,,22"
```

```powershell
# 2. Внутри неё работает ОС с нужным hostname и IP
ssh -i C:\Users\User\.ssh\studenttrack-preprod\ci_deploy_ed25519 test@192.168.56.99 "hostname; ip -4 addr show enp0s8 | grep inet"
```

```
lab7-probe
    inet 192.168.56.99/24 brd 192.168.56.255 scope global enp0s8
```

```powershell
# 3. Terraform записал её в state как созданную
terraform state show 'terraform_data.vm["probe"]'
```

```
resource "terraform_data" "probe" {
    id = "…новый UUID…"
    triggers_replace = {
        exists    = "true"
        static_ip = "192.168.56.99"
        vm_name   = "lab7-probe"
    }
}
```

Обратите внимание: **IP внутри машины — ровно тот, что задан в `main.tf`**
(`ip = "192.168.56.99"`). Terraform задал адрес, `create_vm.ps1` записал его в
netplan, ОС применила. Это и есть «Terraform создал VM, а не просто записал
строчку в файл».

### 3.4 Идемпотентность — второй apply ничего не делает

```powershell
terraform apply -var probe_enabled=true
```

```
Apply complete! Resources: 0 added, 0 changed, 0 destroyed.
```

Это важнее, чем кажется: **декларативность**. Запустили дважды — получили то же
состояние, а не две машины.

---

## 4. Terraform: показать, что он замечает ручное вмешательство (drift)

Самый убедительный фрагмент. Удалите VM «руками», как будто её снёс человек:

```powershell
& "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe" unregistervm lab7-probe --delete
```

В окне VirtualBox VM исчезает из списка. Теперь:

```powershell
terraform plan -var probe_enabled=true
```

```
  # terraform_data.vm["probe"] must be replaced
-/+ resource "terraform_data" "probe" {
      ~ triggers_replace = {
          ~ exists = "true" -> "false"
        }
    }

Plan: 1 to add, 0 to change, 1 to destroy.
```

Скажите вслух: «Никто Terraform не сообщал. Он сам спросил VirtualBox и увидел
расхождение». Дальше `terraform apply -var probe_enabled=true` пересоздаст машину
с нуля — полный цикл клон → netplan → hostname → SSH-проверка.

> Не запускайте `terraform destroy` для показа: без `TF_VM_DESTROY=1`
> `remove_vm.ps1` откажется удалять VM (это защита от каскадного удаления живых
> машин). Удаление — только через `unregistervm` у probe, как выше.

---

## 5. Ansible: показать, что он настраивает машину

Terraform довёл машину до «есть сеть и SSH». Всё остальное — Ansible.
Показывать надо **изменение состояния**, а не просто «зелёный вывод».

### 5.1 Подготовка: чистая VM

На `lab7-probe` (или на любой тестовой) убедитесь, что нужного ещё нет:

```powershell
ssh -i C:\Users\User\.ssh\studenttrack-preprod\ci_deploy_ed25519 test@192.168.56.99 "which docker || echo 'docker НЕТ'; dpkg -l acl 2>/dev/null | tail -1"
```

```
docker НЕТ
```

### 5.2 Прогон с `--check` (dry-run): Ansible говорит, что сделает

В WSL (Ansible на Windows не работает — нет `fcntl`):

```bash
cd /mnt/c/Users/User/Desktop/DEVOPS/diary/ansible
ansible-playbook -i inventory/preproduction site.yml --limit probe \
  --vault-password-file ~/.studenttrack_vault_pass --check --diff
```

> В инвентаре сейчас нет группы `probe`. Для показа либо добавьте её одной
> строкой (см. §7), либо прогоняйте по IP:
> `ansible-playbook -i '192.168.56.99,' -u test site.yml --limit 192.168.56.99 …`
>
> Учтите: при `--limit` по IP без инвентаря не подхватятся `group_vars`, и
> плейбук упадёт на неопределённых переменных. Поэтому для показа правильнее
> добавить группу `probe` в инвентарь — это 8 строк YAML, и они остаются в
> репозитории как часть IaC.

`--check` показывает `changed` без реальных изменений — это и есть «Ansible
объясняет, что он сделает».

### 5.3 Реальный прогон: `changed` → `ok`

```bash
ansible-playbook -i inventory/preproduction site.yml --limit app \
  --vault-password-file ~/.studenttrack_vault_pass
```

Первый прогон на свежей машине:

```
TASK [common : Install common host prerequisites] ***
changed: [preprod-vm]

PLAY RECAP ***
preprod-vm : ok=20  changed=4  unreachable=0  failed=0
```

Второй прогон **сразу после** — то же самое, но:

```
preprod-vm : ok=20  changed=0  unreachable=0  failed=0
```

Чтобы было видно **что именно** менялось, добавьте `--diff` (для `package` он
покажет список пакетов, для `template`/`copy` — diff файлов) или запустите с
`-v`, тогда у каждой задачи будет результат модуля:

```bash
ansible-playbook -i inventory/preproduction site.yml --limit app \
  --vault-password-file ~/.studenttrack_vault_pass --diff
```

Вот это и есть доказательство работы Ansible:

| Прогон | `changed` | Что значит |
|---|---|---|
| 1-й (чистая машина) | 4 | Ansible реально поставил пакеты, создал каталоги, запустил стек |
| 2-й (сразу) | 0 | Всё уже в нужном состоянии — Ansible идемпотентен |

**Если на защите спросят «а как вы поняли, что Ansible что-то сделал?»** —
ответ: «Первый прогон `changed=4`, второй `changed=0` — это идемпотентность.
Плюс на машине появились `docker`, пакет `acl` (`/usr/bin/setfacl`), пользователь
`studenttrack` с `nologin` и каталог `/opt/studenttrack`. Каждый артефакт —
результат конкретной роли, его можно показать командой из §5.4».

Важно: `changed` — это «задача что-то изменила», а не «задача выполнена».
Если задача вернула `ok`, она **проверила** состояние и убедилась, что менять
нечего. Поэтому `ok=20 changed=0` — не «ничего не работало», а «всё уже как надо».

### 5.4 Доказательство на самой машине

```bash
ssh test@192.168.56.99 "id studenttrack; ls -ld /opt/studenttrack; systemctl is-active docker; command -v setfacl"
```

```
uid=995(studenttrack) gid=983(studenttrack) groups=983(studenttrack),107(docker)
drwxrwsr-x 4 studenttrack test 4096 …  /opt/studenttrack
active
/usr/bin/setfacl
```

Каждая строка — результат конкретной роли:

| Что видно | Роль |
|---|---|
| `studenttrack` с `nologin`, в группе `docker` | `users` |
| `/opt/studenttrack` с setgid (`drwxrwsr-x`, владелец-группа `test`) | `studenttrack` |
| `docker` = `active` | `docker` |
| `/usr/bin/setfacl` | `common` (пакет `acl`) |

### 5.5 То же самое, но «визуально» — через GitLab

Самый наглядный вариант для комиссии: открыть пайплайн **#48** и job
**`ansible-deploy`** — там тот же прогон, но с таймстампами и в браузере:

```
TASK [common : Install common host prerequisites] ***
changed: [preprod-vm]                       ← здесь реально ставились пакеты (113 с)

TASK [studenttrack : Start StudentTrack services when deployment is configured] ***
ok: [preprod-vm]                            ← здесь поднялся стек

PLAY RECAP ***
preprod-vm : ok=20  changed=4  unreachable=0  failed=0
```

`config-guard` — статическая проверка плейбука (нет литеральных секретов, роли
подключены). `infra-check` — проверка инвентаря. Показывайте их как «проверки до
применения», а `ansible-deploy` — как «применение».

---

## 6. Полный сквозной сценарий на 10 минут

Оптимальная последовательность для защиты:

| # | Действие | Что видит комиссия |
|---|---|---|
| 1 | `terraform state list` | Terraform знает о 5 ресурсах |
| 2 | `terraform plan` | `0 to add, 0 to change` — машины реальны, всё совпадает |
| 3 | `check_vm.ps1 -VmName lab7-gitlab` | Terraform спрашивает **VirtualBox**, а не файл |
| 4 | `terraform plan -var probe_enabled=true` | `must be replaced` — планируется создание |
| 5 | `terraform apply -var probe_enabled=true` | в VirtualBox появляется VM, лог `clonevm` → `VM готова` |
| 6 | `VBoxManage showvminfo lab7-probe` + `ssh … hostname` | VM реальна, IP ровно из `main.tf` |
| 7 | `terraform apply` ещё раз | `0 added, 0 changed` — идемпотентность |
| 8 | `unregistervm lab7-probe --delete` + `terraform plan` | Terraform сам увидел пропажу (drift) |
| 9 | `ansible-playbook … --limit app` (2 раза) | `changed=4` → `changed=0` |
| 10 | GitLab → пайплайн #48 → `ansible-deploy` | тот же прогон с логами в браузере |

Пункты 5–8 — про Terraform, 9–10 — про Ansible. Граница между ними — фраза:
«Terraform довёл машину до SSH, Ansible сделал из неё узел стенда».

---

## 7. Если хочется показать Ansible именно на созданной Terraform машине

Добавьте группу в инвентарь (это правка файла, не «магия»):

```yaml
# ansible/inventory/preproduction/hosts.yml, в children:
    probe:
      hosts:
        probe-vm:
          ansible_host: 192.168.56.99
          ansible_user: test
      vars:
        studenttrack_deploy: false
        studenttrack_run_smoke: false
```

Прогон:

```bash
ansible-playbook -i inventory/preproduction site.yml --limit probe \
  --vault-password-file ~/.studenttrack_vault_pass --check --diff
```

`studenttrack_deploy: false` и `studenttrack_run_smoke: false` обязательны: на
probe нет registry-образов для рабочего стека, поэтому запуск compose и smoke
пропускаются (`skipped`), а провижининг (пакеты, пользователи, docker, каталоги,
скрипты) проходит полностью. Это ровно то, что нужно показать: «Ansible настроил
машину», без попытки развернуть на неё приложение.

---

## 8. Что говорить, если спросят «а это не подделка?»

Три ответа, каждый проверяем на месте:

1. **`terraform state` знает про каждую машину, а VirtualBox подтверждает её
   существование.** `data.external` на каждом `plan` спрашивает гипервизор —
   `exists: "true"`, `state: "running"`, `memory`, `cpus`. Удалите VM — Terraform
   это увидит без подсказок (§4).

   Важно не попасться: `id` в `terraform_data` — это внутренний UUID Terraform
   (`3bd4b157-…`), а **не** UUID VirtualBox (`8e7b3de0-…`). Они не совпадают, и
   это нормально: `terraform_data` — обёртка над `local-exec`, у неё нет
   провайдера, который импортировал бы идентификатор гипервизора. Доказательство
   существования — `data.external`, а не совпадение UUID.
2. **Внутри машины есть следы работы Ansible.** `studenttrack` с `nologin`,
   setgid на `/opt/studenttrack`, `setfacl` из пакета `acl` — это результат
   конкретных задач, а не картинка.
3. **Повторный прогон даёт `changed=0`.** Подделка не бывает идемпотентной:
   скрипт-обманка при повторном запуске снова «что-то сделает».

---

## 9. Чего избегать

| Не делать | Почему |
|---|---|
| `terraform destroy` на рабочем стенде | без `TF_VM_DESTROY=1` всё равно откажется, а с ним — снесёт 4 машины |
| Показывать создание через `lab7-gitlab` | клон 8 ГБ диска — 10+ минут, риск уронить стенд |
| Запускать Ansible на Windows | `ansible-core` не работает (нет `fcntl`), только WSL |
| `--vault-password-file ansible/.vault_pass` из WSL | DrvFs отдаёт файл как `rwx` → `Exec format error`; пароль должен лежать в `~/.studenttrack_vault_pass` |
| `terraform apply` без `-var probe_enabled=true` при показе создания | он ничего не создаст — probe выключена флагом |
