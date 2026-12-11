#!/usr/bin/env bash
# Shared test helpers for DevOps CA3 test suite

PASS_COUNT=0
FAIL_COUNT=0
SKIP_COUNT=0

RESULTS_MD="${RESULTS_MD:-}"

record_test() {
    local name="$1"
    local objective="$2"
    local expected="$3"
    local actual="$4"
    local status="$5"
    local ts
    ts="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"

    case "$status" in
        PASS) PASS_COUNT=$((PASS_COUNT + 1)) ;;
        FAIL) FAIL_COUNT=$((FAIL_COUNT + 1)) ;;
        SKIP) SKIP_COUNT=$((SKIP_COUNT + 1)) ;;
    esac

    echo "[${status}] ${name} — ${actual} (${ts})"

    if [ -n "$RESULTS_MD" ]; then
        cat >> "$RESULTS_MD" <<EOF
| ${name} | ${objective} | ${expected} | ${actual} | **${status}** | ${ts} |
EOF
    fi
}

print_summary() {
    echo "----------------------------------------------------------"
    echo "Summary: PASS=${PASS_COUNT} | FAIL=${FAIL_COUNT} | SKIP=${SKIP_COUNT}"
    echo "----------------------------------------------------------"
    [ "$FAIL_COUNT" -eq 0 ]
}
