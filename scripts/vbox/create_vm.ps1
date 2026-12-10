# Создание VM для multi-VM архитектуры ЛР7.
#
# Логика:
#   1) один раз создаёт «золотую базу» lab7-golden (клон app-server);
#   2) клонирует золотую базу в целевую VM (app-server больше не трогается);
#   3) настраивает: память, netplan (статический IP), hostname, passwordless sudo.
# Скрипт идемпотентен: если целевая VM уже есть — клонирование пропускается.
param(
    [string]$SourceVm = "app-server",
    [string]$GoldenVm = "lab7-golden",
    [Parameter(Mandatory = $true)][string]$TargetVm,
    [Parameter(Mandatory = $true)][string]$StaticIp,
    [Parameter(Mandatory = $true)][int]$NatPort,
    [int]$MemoryMb = 1024,
    [int]$CpuCount = 1,
    [string]$SshKey = "$env:USERPROFILE\.ssh\studenttrack-preprod\ci_deploy_ed25519"
)

# stderr-прогресс VBoxManage не должен прерывать скрипт
$ErrorActionPreference = "Continue"

$vb = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"
$sshBase = @("-i", $SshKey, "-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=/dev/null", "-o", "ConnectTimeout=8")

function Log($m) { Write-Host "[create_vm] $m" }
function VmState($name) {
    $line = (& $vb showvminfo $name --machinereadable 2>$null | Select-String '^VMState=').Line
    if ($line -match '"([^"]+)"') { return $Matches[1] }
    return "notfound"
}
function VmExists($name) { return [bool]((& $vb list vms 2>$null) -match "`"$name`"") }
function Ensure-SourceRunning {
    if (VmExists $SourceVm) {
        if ((VmState $SourceVm) -ne "running") {
            Log "Включаю базовую VM $SourceVm обратно"
            & $vb startvm $SourceVm --type headless 2>&1 | Out-Null
        }
    }
}

# --- 0. Если целевая VM уже настроена и доступна — ничего не делаем ---
# Идемпотентность повторного terraform apply: не трогаем работающие VM
# (modifyvm на running-VM падает, а ждать SSH на отсутствующий NAT-порт — таймаут).
if ((VmExists $TargetVm) -and (VmState $TargetVm) -eq "running") {
    & ssh @sshBase "test@$StaticIp" "true" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Log "VM $TargetVm уже настроена и доступна по $StaticIp — пропуск"
        exit 0
    }
}

# --- 1. Золотая база (один раз) ---
if (-not (VmExists $GoldenVm)) {
    Log "Создаю золотую базу $GoldenVm из $SourceVm"
    & $vb controlvm $SourceVm acpipowerbutton 2>$null | Out-Null
    for ($i = 0; $i -lt 60; $i++) {
        if ((VmState $SourceVm) -eq "poweroff") { break }
        Start-Sleep -Seconds 3
    }
    if ((VmState $SourceVm) -ne "poweroff") {
        Log "Жёсткое выключение $SourceVm"
        & $vb controlvm $SourceVm poweroff 2>$null | Out-Null
        Start-Sleep -Seconds 5
    }
    try {
        & $vb clonevm $SourceVm --name $GoldenVm --register --mode all 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "clonevm золотой базы завершился с кодом $LASTEXITCODE" }
    }
    finally {
        Ensure-SourceRunning
    }
}
else {
    Log "Золотая база $GoldenVm уже существует"
}

# --- 2. Клонирование целевой VM ---
if (-not (VmExists $TargetVm)) {
    if ((VmState $GoldenVm) -eq "running") {
        & $vb controlvm $GoldenVm poweroff 2>$null | Out-Null
        Start-Sleep -Seconds 3
    }
    Log "Клонирую $GoldenVm -> $TargetVm"
    & $vb clonevm $GoldenVm --name $TargetVm --register --mode all 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "clonevm целевой VM завершился с кодом $LASTEXITCODE" }
}
else {
    Log "Целевая VM $TargetVm уже существует — клонирование пропущено"
}

# --- 3. Память и vCPU ---
& $vb modifyvm $TargetVm --memory $MemoryMb --cpus $CpuCount 2>&1 | Out-Null

# --- 4. Сеть для bootstrap: host-only отключён, NAT-проброс ---
$natpfSpec = "ssh,tcp,127.0.0.1,$NatPort,,22"
& $vb modifyvm $TargetVm --cableconnected2 off 2>&1 | Out-Null
& $vb modifyvm $TargetVm --natpf1 delete ssh 2>&1 | Out-Null
& $vb modifyvm $TargetVm --natpf1 $natpfSpec 2>&1 | Out-Null

# --- 5. Старт ---
if ((VmState $TargetVm) -ne "running") {
    Log "Запускаю $TargetVm"
    & $vb startvm $TargetVm --type headless 2>&1 | Out-Null
}

# --- 6. Ждём SSH через NAT ---
Log "Ожидаю SSH через 127.0.0.1:$NatPort (VM $TargetVm)"
$ready = $false
for ($i = 0; $i -lt 72; $i++) {
    Start-Sleep -Seconds 5
    & ssh @sshBase -p $NatPort "test@127.0.0.1" "true" 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { $ready = $true; break }
}
if (-not $ready) { throw "SSH через NAT не поднялся для $TargetVm" }

# --- 7. netplan / hostname / passwordless sudo ---
Log "Настраиваю сеть/hostname/sudo внутри $TargetVm"
$netplan = @"
network:
  version: 2
  renderer: networkd
  ethernets:
    enp0s3:
      dhcp4: true
      dhcp4-overrides:
        use-dns: false
      nameservers:
        # 10.0.2.3 — DNS-прокси NAT VirtualBox (форвардит через хост, работает
        # стабильно). Публичные 8.8.8.8/1.1.1.1 из контейнеров периодически
        # недоступны: ansible-galaxy/docker получали "Temporary failure in
        # name resolution". Оставлены как резерв после NAT-резолвера.
        addresses: [10.0.2.3, 1.1.1.1]
    enp0s8:
      dhcp4: false
      addresses:
        - $StaticIp/24
"@
$b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($netplan))
$bootstrap = "echo 'test' | sudo -S bash -c `"rm -f /etc/netplan/*.yaml && echo '$b64' | base64 -d > /etc/netplan/60-preprod.yaml && chmod 600 /etc/netplan/60-preprod.yaml && echo 'test ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/99-test-nopasswd && chmod 440 /etc/sudoers.d/99-test-nopasswd && hostnamectl set-hostname $TargetVm`""
& ssh @sshBase -p $NatPort "test@127.0.0.1" $bootstrap 2>&1 | Out-Null

# --- 8. Возвращаем host-only, применяем netplan ---
Log "Подключаю host-only и применяю netplan ($TargetVm)"
& $vb controlvm $TargetVm setlinkstate2 on 2>&1 | Out-Null
Start-Sleep -Seconds 5
& ssh @sshBase -p $NatPort "test@127.0.0.1" "echo 'test' | sudo -S netplan apply" 2>&1 | Out-Null

# --- 9. Проверка по статическому IP ---
Log "Проверяю SSH на $StaticIp ($TargetVm)"
$ok = $false
for ($i = 0; $i -lt 30; $i++) {
    & ssh @sshBase "test@$StaticIp" "echo VM_READY; hostname" 2>$null
    if ($LASTEXITCODE -eq 0) { $ok = $true; break }
    Start-Sleep -Seconds 5
}
if (-not $ok) { throw "VM $TargetVm недоступна по $StaticIp" }
Log "VM готова: $TargetVm @ $StaticIp"
