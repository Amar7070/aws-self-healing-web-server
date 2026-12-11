#!/usr/bin/env bash
# ==============================================================================
# Custom Nagios/NRPE Plugin: Memory Utilization (%)
# Uses MemTotal and MemAvailable from /proc/meminfo.
# Exit codes: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================
set -uo pipefail

WARN=80
CRIT=90

while getopts "w:c:" opt; do
    case "$opt" in
        w) WARN="$OPTARG" ;;
        c) CRIT="$OPTARG" ;;
        *) echo "UNKNOWN - Invalid arguments"; exit 3 ;;
    esac
done

MEM_TOTAL_KB=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
MEM_AVAIL_KB=$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo)

if [ -z "$MEM_TOTAL_KB" ] || [ -z "$MEM_AVAIL_KB" ] || [ "$MEM_TOTAL_KB" -le 0 ]; then
    echo "UNKNOWN - Unable to parse /proc/meminfo"
    exit 3
fi

MEM_USED_KB=$((MEM_TOTAL_KB - MEM_AVAIL_KB))
USAGE=$(( (100 * MEM_USED_KB) / MEM_TOTAL_KB ))
USED_MB=$((MEM_USED_KB / 1024))
TOTAL_MB=$((MEM_TOTAL_KB / 1024))
PERF="mem_util=${USAGE}%;${WARN};${CRIT};0;100 mem_used=${USED_MB}MB;;;0;${TOTAL_MB}"

if [ "$USAGE" -ge "$CRIT" ]; then
    echo "CRITICAL - Memory utilization is ${USAGE}% (${USED_MB}MB/${TOTAL_MB}MB) | ${PERF}"
    exit 2
elif [ "$USAGE" -ge "$WARN" ]; then
    echo "WARNING - Memory utilization is ${USAGE}% (${USED_MB}MB/${TOTAL_MB}MB) | ${PERF}"
    exit 1
else
    echo "OK - Memory utilization is ${USAGE}% (${USED_MB}MB/${TOTAL_MB}MB) | ${PERF}"
    exit 0
fi
