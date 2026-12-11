#!/usr/bin/env bash
# ==============================================================================
# Custom Nagios/NRPE Plugin: Nginx Service & Process Status
# Exit codes: 0=OK, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================
set -uo pipefail

if ! command -v systemctl >/dev/null 2>&1; then
    echo "UNKNOWN - systemctl not found"
    exit 3
fi

if systemctl is-active --quiet nginx; then
    PROC_COUNT=$(pgrep -x nginx | wc -l)
    if [ "$PROC_COUNT" -ge 1 ]; then
        echo "OK - Nginx is active and running (${PROC_COUNT} processes) | nginx_procs=${PROC_COUNT};;;0;"
        exit 0
    else
        echo "CRITICAL - Nginx systemd unit active but no nginx processes found | nginx_procs=0;;;0;"
        exit 2
    fi
else
    STATE=$(systemctl is-active nginx 2>/dev/null || echo "inactive")
    echo "CRITICAL - Nginx service is ${STATE} | nginx_procs=0;;;0;"
    exit 2
fi
