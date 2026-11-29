# Автоматическое создание рабочей предэксплуатационной VM.
#
# Скрипт вызывается Terraform через local-exec. Он:
#   1) если целевой VM ещё нет — клонирует базовую VM (app-server);
#   2) поднимает клон с NAT-плечом и переводит на статический IP;
#   3) настраивает netplan/hostname/passwordless-sudo и чистит унаследованный релиз.
# Никаких ручных шагов: результат — готовая VM, доступная по SSH на StaticIp.
# Скрипт идемпотентен: повторный запуск использует уже созданную VM.
param(
    [string]$SourceVm = "app-server",
    [string]$TargetVm = "preprod-tf",
    [string]$StaticIp = "192.168.56.12",
    [int]$NatPort = 2227,
    [string]$SshKey = "$env:USERPROFILE\.ssh\studenttrack-preprod\ci_deploy_ed25519"
)

# Не превращаем stderr-прогресс VBoxManage в терминирующие ошибки;
# критичные шаги проверяем по $LASTEXITCODE явно.
$ErrorActionPreference = "Continue"

$vb = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$sshBase = @("-i", $SshKey, "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "ConnectTimeout=8")

function Log($m) { Write-Host "[create_vm] $m" }

function VmState($name) {
    $line = (& $vb showvminfo $name --machinereadable 2>$null | Select-String '^VMState=').Line
    if ($line -match '"([^"]+)"') { return $Matches[1] }
    return "notfound"
}

function VmExists($name) {
    return [bool]((& $vb list vms 2>$null) -match "`"$name`"")
}

function Ensure-SourceRunning {
    if (VmExists $SourceVm) {
        if ((VmState $SourceVm) -ne "running") {
            Log "Включаю базовую VM $SourceVm обратно"
            & $vb startvm $SourceVm --type headless 2>&1 | Out-Null
        }
    }
}

# --- 1. Клонирование (только если целевой VM ещё нет) ---
if (-not (VmExists $TargetVm)) {
    Log "Выключаю базовую VM $SourceVm для клона"
    & $vb controlvm $SourceVm acpipowerbutton 2>$null | Out-Null
    for ($i = 0; $i -lt 60; $i++) {
        if ((VmState $SourceVm) -eq "poweroff") { break }
        Start-Sleep -Seconds 3
    }
    if ((VmState $SourceVm) -ne "poweroff") {
        Log "Грациозное выключение не успело — жёсткое выключение $SourceVm"
        & $vb controlvm $SourceVm poweroff 2>$null | Out-Null
        Start-Sleep -Seconds 5
    }
    try {
        Log "Клонирую $SourceVm -> $TargetVm"
        & $vb clonevm $SourceVm --name $TargetVm --register --mode all 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "clonevm завершился с кодом $LASTEXITCODE" }
    }
    finally {
        Ensure-SourceRunning
    }
}
else {
    Log "Целевая VM $TargetVm уже существует — клонирование пропущено"
}

# --- 2. Сеть для первого подключения: host-only отключён, NAT-проброс ---
$natpfSpec = "ssh,tcp,127.0.0.1,$NatPort,,22"
& $vb modifyvm $TargetVm --cableconnected2 off 2>&1 | Out-Null
& $vb modifyvm $TargetVm --natpf1 delete ssh 2>&1 | Out-Null
& $vb modifyvm $TargetVm --natpf1 $natpfSpec 2>&1 | Out-Null

# --- 3. Стартуем ---
if ((VmState $TargetVm) -ne "running") {
    Log "Запускаю $TargetVm"
    & $vb startvm $TargetVm --type headless 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "startvm завершился с кодом $LASTEXITCODE" }
}

# --- 4. Ждём SSH через NAT ---
Log "Ожидаю SSH через 127.0.0.1:$NatPort"
$ready = $false
for ($i = 0; $i -lt 60; $i++) {
    Start-Sleep -Seconds 5
    & ssh @sshBase -p $NatPort "test@127.0.0.1" "true" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
}
if (-not $ready) { throw "SSH через NAT не поднялся" }

# --- 5. Внутри клона: netplan (.12), hostname, passwordless sudo ---
Log "Настраиваю сеть/hostname/sudo внутри $TargetVm"
$netplan = @"
network:
  version: 2
  renderer: networkd
  ethernets:
    enp0s3:
      dhcp4: true
    enp0s8:
      dhcp4: false
      addresses:
        - $StaticIp/24
"@
$b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($netplan))
$bootstrap = "echo 'test' | sudo -S bash -c `"rm -f /etc/netplan/*.yaml && echo '$b64' | base64 -d > /etc/netplan/60-preprod.yaml && chmod 600 /etc/netplan/60-preprod.yaml && echo 'test ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/99-test-nopasswd && chmod 440 /etc/sudoers.d/99-test-nopasswd && hostnamectl set-hostname $TargetVm`""
& ssh @sshBase -p $NatPort "test@127.0.0.1" $bootstrap 2>&1 | Out-Null

# --- 6. Возвращаем host-only и применяем netplan ---
Log "Подключаю host-only и применяю netplan"
& $vb controlvm $TargetVm setlinkstate2 on 2>&1 | Out-Null
Start-Sleep -Seconds 5
& ssh @sshBase -p $NatPort "test@127.0.0.1" "echo 'test' | sudo -S netplan apply" 2>&1 | Out-Null

# --- 7. Чистим унаследованный релиз ЛР6 ---
Log "Чищу унаследованный релиз"
& ssh @sshBase -p $NatPort "test@127.0.0.1" "echo 'test' | sudo -S bash -c 'docker rm -f `$(docker ps -aq) 2>/dev/null; docker volume rm studenttrack_release_pgdata 2>/dev/null; echo CLEANED'" 2>&1 | Out-Null

# --- 8. Проверяем доступность по статическому IP ---
Log "Проверяю SSH на $StaticIp"
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
    & ssh @sshBase "test@$StaticIp" "echo VM_READY; hostname" 2>$null
    if ($LASTEXITCODE -eq 0) { $ok = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $ok) { throw "VM недоступна по $StaticIp" }
Log "VM готова: $TargetVm @ $StaticIp"
