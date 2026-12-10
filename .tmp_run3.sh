cd /mnt/c/Users/User/Desktop/DEVOPS/diary/ansible
echo '=== syntax-check ==='
ansible-playbook -i inventory/preproduction site.yml --vault-password-file ~/.studenttrack_vault_pass --syntax-check 2>&1 | tail -2
echo '=== прогон docker-роли на probe (docker.io -> docker-ce) ==='
ansible-playbook -i inventory/preproduction site.yml --limit probe --vault-password-file ~/.studenttrack_vault_pass 2>&1 | tail -30