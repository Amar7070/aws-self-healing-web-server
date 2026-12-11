#!/usr/bin/env bash
# Nagios Core Monitoring Tests (Control & Monitoring Server)
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tests/lib.sh
source "${SCRIPT_DIR}/lib.sh"

echo "=== Nagios Core Tests ==="

if ! command -v nagios4 >/dev/null 2>&1; then
    record_test "Nagios suite" "Validate Nagios Core on Control Node" "nagios4 installed" "nagios4 not installed locally" "SKIP"
    print_summary
    exit 0
fi

if sudo nagios4 -v /etc/nagios4/nagios.cfg >/dev/null 2>&1; then
    record_test "Nagios config syntax" "Run nagios4 -v" "0 errors" "Configuration valid" "PASS"
else
    record_test "Nagios config syntax" "Run nagios4 -v" "0 errors" "Config validation failed" "FAIL"
fi

for svc in nagios4 apache2; do
    if systemctl is-active --quiet "$svc"; then
        record_test "Service ${svc}" "Verify ${svc} is active" "active" "active" "PASS"
    else
        record_test "Service ${svc}" "Verify ${svc} is active" "active" "inactive" "FAIL"
    fi
done

print_summary
