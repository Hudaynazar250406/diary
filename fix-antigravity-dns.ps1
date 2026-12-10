# fix-antigravity-dns.ps1
# Назначение: восстановить разрешение имён Google AI-эндпоинтов Antigravity IDE,
# которые режутся на уровне DNS (UDP/53 таймаутит только для этих имён).
# Проверено 08.12.2026: TCP/443 до этих IP доступен, TLS отдаёт HTTP 404.
#
# Запуск (от администратора):
#   powershell -ExecutionPolicy Bypass -File fix-antigravity-dns.ps1 -Apply
# Откат:
#   powershell -ExecutionPolicy Bypass -File fix-antigravity-dns.ps1 -Revert
#
# Правка только внутри маркированного блока; остальной hosts не трогается.

param(
    [switch]$Apply,
    [switch]$Revert
)

$ErrorActionPreference = 'Stop'
$hostsPath = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
$marker   = '# >>> antigravity-dns-fix >>>'
$markerEnd= '# <<< antigravity-dns-fix <<<'

# IP из ответа dns.google (DoH), все проверены по TLS на HTTP 404 = эндпоинт живой
$targets = [ordered]@{
    'cloudcode-pa.googleapis.com'       = @('172.217.112.4','172.217.115.4','172.217.118.4')
    'daily-cloudcode-pa.googleapis.com' = @('172.217.112.4','172.217.115.4','172.217.118.4')
    'aicode.googleapis.com'             = @('172.217.112.4','172.217.115.4','172.217.118.4')
}

function Test-Admin {
    $id = [Security.Principal.WindowsIdentity]::GetCurrent()
    (New-Object Security.Principal.WindowsPrincipal($id)).IsInRole(
        [Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-Admin)) {
    Write-Error 'Нужны права администратора. Запустите PowerShell от имени администратора.'
    exit 1
}

function Get-CleanHosts {
    $lines = Get-Content -LiteralPath $hostsPath -ErrorAction Stop
    $out = New-Object System.Collections.Generic.List[string]
    $inside = $false
    foreach ($l in $lines) {
        if ($l.Trim() -eq $marker)    { $inside = $true;  continue }
        if ($l.Trim() -eq $markerEnd) { $inside = $false; continue }
        if (-not $inside) { $out.Add($l) }
    }
    ,$out
}

function Save-Backup {
    $bak = "$hostsPath.bak-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
    Copy-Item -LiteralPath $hostsPath -Destination $bak -Force
    $bak
}

if ($Revert) {
    $bak = Save-Backup
    $clean = Get-CleanHosts
    Set-Content -LiteralPath $hostsPath -Value $clean -Encoding ASCII
    ipconfig /flushdns | Out-Null
    Write-Host "Блок удалён. Бэкап: $bak"
    exit 0
}

if (-not $Apply) {
    Write-Host 'Укажите -Apply или -Revert'
    exit 1
}

$bak = Save-Backup
$clean = Get-CleanHosts

$block = New-Object System.Collections.Generic.List[string]
$block.Add('')
$block.Add($marker)
$block.Add('# Antigravity IDE: DNS-имена режутся провайдером, доступ по IP проверен')
foreach ($name in $targets.Keys) {
    foreach ($ip in $targets[$name]) {
        $block.Add(('{0,-17} {1}' -f $ip, $name))
    }
}
$block.Add($markerEnd)

$final = @($clean) + @($block)
Set-Content -LiteralPath $hostsPath -Value $final -Encoding ASCII
ipconfig /flushdns | Out-Null

Write-Host "Готово. Бэкап: $bak"
Write-Host '--- проверка разрешения имён ---'
foreach ($name in $targets.Keys) {
    try {
        $r = Resolve-DnsName $name -Type A -ErrorAction Stop |
             Where-Object IPAddress | Select-Object -First 1
        Write-Host ("  OK   {0,-36} {1}" -f $name, $r.IPAddress)
    } catch {
        Write-Host ("  FAIL {0}" -f $name)
    }
}
Write-Host 'Перезапустите Antigravity IDE полностью (все процессы Antigravity IDE.exe).'
