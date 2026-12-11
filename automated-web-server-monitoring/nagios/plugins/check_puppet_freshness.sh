#!/usr/bin/env bash
# ==============================================================================
# Custom Nagios/NRPE Plugin: Puppet Execution Freshness
# Reads /var/lib/puppet-enforce/last_run.json
# Exit codes: 0=OK, 1=WARNING, 2=CRITICAL, 3=UNKNOWN
# ==============================================================================
set -uo pipefail

WARN=600
CRIT=1200
STATE_FILE="/var/lib/puppet-enforce/last_run.json"

while getopts "w:c:" opt; do
    case "$opt" in
        w) WARN="$OPTARG" ;;
        c) CRIT="$OPTARG" ;;
        *) echo "UNKNOWN - Invalid arguments"; exit 3 ;;
    esac
done

if [ ! -f "$STATE_FILE" ]; then
    echo "CRITICAL - Puppet state file not found (${STATE_FILE})"
    exit 2
fi

LAST_EPOCH=$(grep -o '"epoch":[[:space:]]*[0-9]*' "$STATE_FILE" | grep -o '[0-9]*' || echo "")
EXIT_CODE=$(grep -o '"exit_code":[[:space:]]*[0-9]*' "$STATE_FILE" | grep -o '[0-9]*' || echo "")
LAST_TS=$(grep -o '"timestamp":[[:space:]]*"[^"]*"' "$STATE_FILE" | cut -d'"' -f4 || echo "unknown")

if [ -z "$LAST_EPOCH" ] || [ -z "$EXIT_CODE" ]; then
    echo "UNKNOWN - Unable to parse ${STATE_FILE}"
    exit 3
fi

NOW_EPOCH=$(date -u +%s)
AGE=$((NOW_EPOCH - LAST_EPOCH))
PERF="puppet_age=${AGE}s;${WARN};${CRIT};0;"

if [ "$EXIT_CODE" -ne 0 ] && [ "$EXIT_CODE" -ne 2 ]; then
    echo "CRITICAL - Last Puppet run failed (exit_code=${EXIT_CODE} at ${LAST_TS}) | ${PERF}"
    exit 2
elif [ "$AGE" -ge "$CRIT" ]; then
    echo "CRITICAL - Puppet last ran ${AGE}s ago (${LAST_TS}, threshold ${CRIT}s) | ${PERF}"
    exit 2
elif [ "$AGE" -ge "$WARN" ]; then
    echo "WARNING - Puppet last ran ${AGE}s ago (${LAST_TS}, threshold ${WARN}s) | ${PERF}"
    exit 1
else
    echo "OK - Puppet last ran ${AGE}s ago (${LAST_TS}, exit_code=${EXIT_CODE}) | ${PERF}"
    exit 0
fi
