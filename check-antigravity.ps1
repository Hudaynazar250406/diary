# check-antigravity.ps1
# Проверка состояния входа Antigravity IDE: гео выхода, DNS, вердикт сервера по аккаунту.
# Запуск:  pwsh -File check-antigravity.ps1
# Ничего не меняет, только читает логи.

$ErrorActionPreference = 'SilentlyContinue'

function Head($t) { "`n=== $t ===" }

# 1. Выходной IP
Head 'Выходной IP'
$ipinfo = curl.exe -s -m 12 'https://ipinfo.io/json' | ConvertFrom-Json
if ($ipinfo) { "  IP: {0}  {1}, {2}  ({3})" -f $ipinfo.ip, $ipinfo.country, $ipinfo.city, $ipinfo.org }
else { '  не удалось получить (туннель выключен?)' }

# 2. DNS для эндпоинтов, которые режет провайдер
Head 'DNS эндпоинтов'
foreach ($h in 'cloudcode-pa.googleapis.com', 'daily-cloudcode-pa.googleapis.com', 'aicode.googleapis.com') {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        $r = Resolve-DnsName $h -Type A -ErrorAction Stop | Where-Object IPAddress | Select-Object -First 1
        "  OK   {0,-36} {1,-16} {2} ms" -f $h, $r.IPAddress, $sw.ElapsedMilliseconds
    } catch {
        "  FAIL {0,-36} таймаут {1} ms  (нужен фикс hosts)" -f $h, $sw.ElapsedMilliseconds
    }
}

# 3. Вердикт сервера по аккаунту — самый свежий лог бэкенда
Head 'Вердикт сервера (agy.exe)'
$log = Get-ChildItem "$env:USERPROFILE\.gemini\antigravity\log" -Filter 'cli-*.log' -File |
       Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $log) {
    '  логов нет — IDE ни разу не запускалась'
    exit
}
"  лог: $($log.FullName)"
"  изменён: $($log.LastWriteTime)"

$done   = Select-String -Path $log.FullName -Pattern '\[auth-login\].*done' | Select-Object -Last 1
$status = Select-String -Path $log.FullName -Pattern '\[auth-status\].*reason=' | Select-Object -Last 1
$token  = Select-String -Path $log.FullName -Pattern 'has_auth_token' | Select-Object -Last 1

foreach ($item in @(
    @{ Label = 'login';  Line = $done },
    @{ Label = 'status'; Line = $status },
    @{ Label = 'token';  Line = $token }
)) {
    if ($item.Line) {
        $t = ($item.Line.Line -replace '\s+', ' ').Trim()
        $short = ($t -replace '^.*?\[(auth-login|auth-status)\] ', '')
        "  [{0}] {1}" -f $item.Label, $short
    } else {
        "  [{0}] нет записи" -f $item.Label
    }
}

Head 'Итог'
$ok = $false
if ($done   -and $done.Line   -match 'outcome=success') { $ok = $true }
if ($status -and $status.Line -match 'valid=true')       { $ok = $true }

if ($ok) {
    '  ДОСТУП ЕСТЬ — аккаунт принят, агенты должны стартовать.'
} elseif ($done -and $done.Line -match 'failure_kind=(\w+)') {
    "  ОТКАЗ: failure_kind=$($Matches[1]) — аккаунт не прошёл проверку региона/eligibility."
    '  Дальше: заявка на policies.google.com/country-association-form, затем выход и повторный вход в IDE.'
} else {
    '  Неоднозначно: записей о завершённом входе нет. Войдите в IDE и запустите проверку снова.'
}
