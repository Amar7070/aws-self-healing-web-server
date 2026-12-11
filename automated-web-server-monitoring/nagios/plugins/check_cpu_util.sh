#!/usr/bin/env bash
# ==============================================================================
# Custom Nagios/NRPE Plugin: CPU Utilization (%)
# Reads /proc/stat twice (1s interval) to measure actual CPU usage percentage.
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

read_cpu() {
    awk '/^cpu / {print $2, $3, $4, $5, $6, $7, $8}' /proc/stat
}

S1=($(read_cpu))
sleep 1
S2=($(read_cpu))

if [ "${#S1[@]}" -lt 4 ] || [ "${#S2[@]}" -lt 4 ]; then
    echo "UNKNOWN - Unable to read /proc/stat"
    exit 3
fi

IDLE1=$((S1[3] + ${S1[4]:-0}))
IDLE2=$((S2[3] + ${S2[4]:-0}))

TOTAL1=0
TOTAL2=0
for v in "${S1[@]}"; do TOTAL1=$((TOTAL1 + v)); done
for v in "${S2[@]}"; do TOTAL2=$((TOTAL2 + v)); done

DIFF_TOTAL=$((TOTAL2 - TOTAL1))
DIFF_IDLE=$((IDLE2 - IDLE1))

if [ "$DIFF_TOTAL" -le 0 ]; then
    echo "UNKNOWN - Invalid CPU delta"
    exit 3
fi

USAGE=$(( (100 * (DIFF_TOTAL - DIFF_IDLE)) / DIFF_TOTAL ))
PERF="cpu_util=${USAGE}%;${WARN};${CRIT};0;100"

if [ "$USAGE" -ge "$CRIT" ]; then
    echo "CRITICAL - CPU utilization is ${USAGE}% (threshold ${CRIT}%) | ${PERF}"
    exit 2
elif [ "$USAGE" -ge "$WARN" ]; then
    echo "WARNING - CPU utilization is ${USAGE}% (threshold ${WARN}%) | ${PERF}"
    exit 1
else
    echo "OK - CPU utilization is ${USAGE}% | ${PERF}"
    exit 0
fi
