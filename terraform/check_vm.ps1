# Проверка фактического состояния VM для terraform (data "external").
# Печатает JSON-объект (все значения строками — требование external-датасорса):
#   {"exists":"true","state":"running","memory":"8192","cpus":"4"}
#   {"exists":"false","state":"notfound","memory":"0","cpus":"0"}
param(
    [Parameter(Mandatory = $true)][string]$VmName
)

$ErrorActionPreference = "Continue"
$vb = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"

$result = @{ exists = "false"; state = "notfound"; memory = "0"; cpus = "0" }

$registered = (& $vb list vms 2>$null) -join "`n"
if ($registered -match [regex]::Escape("`"$VmName`"")) {
    $info = & $vb showvminfo $VmName --machinereadable 2>$null
    $mem = (($info | Select-String '^memory=') -replace 'memory=', '')
    $cpus = (($info | Select-String '^cpus=') -replace 'cpus=', '')
    $state = (($info | Select-String '^VMState=') -replace 'VMState=', '')
    $result = @{
        exists = "true"
        state  = "$state".Trim().Trim('"')
        memory = "$mem".Trim().Trim('"')
        cpus   = "$cpus".Trim().Trim('"')
    }
}

$result | ConvertTo-Json -Compress
