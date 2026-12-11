#!/usr/bin/env bash
# Puppet Configuration Management & Drift Restoration Tests
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=tests/lib.sh
source "${SCRIPT_DIR}/lib.sh"

DISRUPTIVE=false
for arg in "$@"; do
    [ "$arg" = "--disruptive" ] && DISRUPTIVE=true
done

echo "=== Puppet Tests ==="

if [ ! -f "${PROJ_DIR}/terraform/terraform.tfstate" ] || ! command -v terraform >/dev/null 2>&1; then
    record_test "Puppet remote tests" "Verify Puppet on Managed Web Server" "Provisioned EC2" "No terraform.tfstate" "SKIP"
    print_summary
    exit 0
fi

TARGET_IP=$(terraform -chdir="${PROJ_DIR}/terraform" output -raw public_ip 2>/dev/null || echo "")
SSH_CMD="ssh -i ${PROJ_DIR}/id_rsa -o BatchMode=yes -o ConnectTimeout=5 ubuntu@${TARGET_IP}"

# 1. Manifest syntax & timer active
if $SSH_CMD "sudo puppet parser validate /etc/puppet/code/environments/production/manifests/site.pp" >/dev/null 2>&1; then
    record_test "Puppet manifest syntax" "Validate site.pp on Managed Server" "Exit 0" "Valid" "PASS"
else
    record_test "Puppet manifest syntax" "Validate site.pp on Managed Server" "Exit 0" "Invalid" "FAIL"
fi

if $SSH_CMD "systemctl is-active --quiet puppet-enforce.timer" >/dev/null 2>&1; then
    record_test "Puppet periodic timer" "Verify puppet-enforce.timer is active" "active" "active" "PASS"
else
    record_test "Puppet periodic timer" "Verify puppet-enforce.timer is active" "active" "inactive" "FAIL"
fi

# 2. Drift detection & restoration (only with --disruptive)
if [ "$DISRUPTIVE" = true ]; then
    echo "[+] Injecting controlled config drift in /etc/nginx/sites-available/default..."
    $SSH_CMD "echo '# DRIFT TEST' | sudo tee -a /etc/nginx/sites-available/default >/dev/null"
    $SSH_CMD "sudo /usr/local/sbin/puppet-enforce.sh" >/dev/null 2>&1
    if ! $SSH_CMD "grep -q '# DRIFT TEST' /etc/nginx/sites-available/default"; then
        record_test "Puppet drift restoration" "Inject comment & verify Puppet reverts it" "Drift reverted" "Restored cleanly" "PASS"
    else
        record_test "Puppet drift restoration" "Inject comment & verify Puppet reverts it" "Drift reverted" "Drift remained" "FAIL"
    fi
else
    record_test "Puppet drift restoration" "Inject comment & verify Puppet reverts it" "Pass --disruptive" "Skipped (safe mode)" "SKIP"
fi

print_summary
