#!/usr/bin/env bash
# Master Test Runner — executes all test suites and writes evidence/test-results.md
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
EVIDENCE_DIR="${PROJ_DIR}/evidence"
mkdir -p "$EVIDENCE_DIR"

export RESULTS_MD="${EVIDENCE_DIR}/test-results.md"

DISRUPTIVE_ARG=""
for arg in "$@"; do
    [ "$arg" = "--disruptive" ] && DISRUPTIVE_ARG="--disruptive"
done

cat > "$RESULTS_MD" <<EOF
# Automated Test Results

**Execution Timestamp (UTC):** $(date -u +"%Y-%m-%dT%H:%M:%SZ")
**Mode:** $([ -n "$DISRUPTIVE_ARG" ] && echo "Full (including disruptive drift & self-healing tests)" || echo "Safe / Non-Disruptive")

| Test Name | Objective | Expected Result | Actual Result | Status | Timestamp |
|---|---|---|---|---|---|
EOF

OVERALL_FAIL=0
for suite in test-security.sh test-deployment.sh test-monitoring.sh test-nrpe.sh test-puppet.sh test-recovery.sh; do
    if ! bash "${SCRIPT_DIR}/${suite}" $DISRUPTIVE_ARG; then
        OVERALL_FAIL=1
    fi
done

echo ""
echo "Test report saved to: ${RESULTS_MD}"
exit "$OVERALL_FAIL"
