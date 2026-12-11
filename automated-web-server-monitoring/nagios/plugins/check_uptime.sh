#!/usr/bin/env bash
# ==============================================================================
# Custom Nagios/NRPE Plugin: Server Uptime
# Exit codes: 0=OK, 3=UNKNOWN
# ==============================================================================
set -uo pipefail

if [ ! -r /proc/uptime ]; then
    echo "UNKNOWN - Cannot read /proc/uptime"
    exit 3
fi

UPTIME_SECS=$(awk '{printf "%d", $1}' /proc/uptime)
UPTIME_PRETTY=$(uptime -p 2>/dev/null || echo "up ${UPTIME_SECS}s")

echo "OK - System ${UPTIME_PRETTY} | uptime=${UPTIME_SECS}s;;;0;"
exit 0
