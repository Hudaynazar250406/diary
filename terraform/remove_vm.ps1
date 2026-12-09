# Удаление VM при terraform destroy.
#
# Защита от каскада: terraform_data при замене (drift) вызывает destroy-провижн
# старого инстанса, и без защиты это удаляло бы живую VM. Поэтому реальное
# удаление выполняется только при явном подтверждении:
#
#   $env:TF_VM_DESTROY = "1"; cd terraform; terraform destroy
#
# Без TF_VM_DESTROY=1 скрипт ничего не удаляет и завершается успешно.
param(
    [Parameter(Mandatory = $true)][string]$VmName
)

$ErrorActionPreference = "Continue"
$vb = "C:\Program Files\Oracle\VirtualBox\VBoxManage.exe"

if ($env:TF_VM_DESTROY -ne "1") {
    Write-Host "[remove_vm] пропуск удаления '$VmName': TF_VM_DESTROY != 1 (создание/замена не удаляет VM)"
    exit 0
}

Write-Host "[remove_vm] удаляю VM '$VmName' (TF_VM_DESTROY=1)"
& $vb controlvm $VmName poweroff 2>$null | Out-Null
Start-Sleep -Seconds 3
& $vb unregistervm $VmName --delete 2>$null | Out-Null
Write-Host "[remove_vm] VM '$VmName' удалена"
