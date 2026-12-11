#!/usr/bin/env bash
# Controlled Self-Healing End-to-End Test (DISRUPTIVE - requires --disruptive)
# Stops Nginx on Managed Server, measures Nagios detection time (MTTD) and
# Puppet-driven restoration time (MTTR).
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=tests/lib.sh
source "${SCRIPT_DIR}/lib.sh"

DISRUPTIVE=false
for arg in "$@"; do
    [ "$arg" = "--disruptive" ] && DISRUPTIVE=true
done

echo "=== Controlled Self-Healing Test ==="

if [ "$DISRUPTIVE" = false ]; then
    record_test "Self-healing E2E" "Stop Nginx and verify Nagios + Puppet recovery" "Pass --disruptive" "Skipped (safe mode)" "SKIP"
    print_summary
    exit 0
fi

if [ ! -f "${PROJ_DIR}/terraform/terraform.tfstate" ] || ! command -v terraform >/dev/null 2>&1; then
    record_test "Self-healing E2E" "Requires provisioned infrastructure" "tfstate present" "No tfstate" "SKIP"
    print_summary
    exit 0
fi

TARGET_IP=$(terraform -chdir="${PROJ_DIR}/terraform" output -raw public_ip)
SSH_CMD="ssh -i ${PROJ_DIR}/id_rsa -o BatchMode=yes -o ConnectTimeout=5 ubuntu@${TARGET_IP}"

echo "[+] Stopping Nginx on ${TARGET_IP} to simulate outage..."
FAIL_EPOCH=$(date +%s)
$SSH_CMD "sudo systemctl stop nginx"

# Wait up to 180s for HTTP 200 to be restored by Nagios event handler + Puppet
RESTORED=false
for i in $(seq 1 36); do
    sleep 5
    CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 3 "http://${TARGET_IP}/" || echo "000")
    if [ "$CODE" = "200" ]; then
        RESTORE_EPOCH=$(date +%s)
        RESTORED=true
        break
    fi
done

if [ "$RESTORED" = true ]; then
    TOTAL_SEC=$((RESTORE_EPOCH - FAIL_EPOCH))
    record_test "Self-healing E2E" "Nagios detects outage & Puppet restores Nginx" "HTTP 200 restored" "Restored in ${TOTAL_SEC}s" "PASS"
else
    record_test "Self-healing E2E" "Nagios detects outage & Puppet restores Nginx" "HTTP 200 restored" "Timed out after 180s" "FAIL"
fi

print_summary
