#!/usr/bin/env bash
# NRPE Remote Monitoring Tests (Control Node -> Managed Web Server)
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=tests/lib.sh
source "${SCRIPT_DIR}/lib.sh"

echo "=== NRPE Remote Monitoring Tests ==="

NRPE_BIN="/usr/lib/nagios/plugins/check_nrpe"
if [ ! -x "$NRPE_BIN" ] || [ ! -f "${PROJ_DIR}/terraform/terraform.tfstate" ]; then
    record_test "NRPE suite" "Execute remote check_nrpe tests" "check_nrpe + provisioned target" "Not on provisioned Control Node" "SKIP"
    print_summary
    exit 0
fi

TARGET_IP=$(terraform -chdir="${PROJ_DIR}/terraform" output -raw public_ip 2>/dev/null || echo "")
if [ -z "$TARGET_IP" ]; then
    record_test "NRPE suite" "Read target IP" "Valid IP" "No public_ip" "SKIP"
    print_summary
    exit 0
fi

# 1. NRPE handshake
if OUT=$("$NRPE_BIN" -H "$TARGET_IP" -t 10 2>&1); then
    record_test "NRPE connectivity" "Verify NRPE daemon responds" "NRPE v4.x" "$OUT" "PASS"
else
    record_test "NRPE connectivity" "Verify NRPE daemon responds" "NRPE v4.x" "$OUT" "FAIL"
fi

# 2. All configured NRPE checks
for chk in check_cpu_util check_mem_util check_disk_root check_nginx_service check_puppet_freshness check_uptime; do
    if OUT=$("$NRPE_BIN" -H "$TARGET_IP" -t 10 -c "$chk" 2>&1); then
        record_test "NRPE ${chk}" "Execute remote ${chk}" "Exit 0 (OK)" "$OUT" "PASS"
    else
        record_test "NRPE ${chk}" "Execute remote ${chk}" "Exit 0 (OK)" "$OUT" "FAIL"
    fi
done

print_summary
