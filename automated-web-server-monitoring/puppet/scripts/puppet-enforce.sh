#!/usr/bin/env bash
# ==============================================================================
# Puppet Periodic & On-Demand Enforcement Wrapper
# - Uses flock to prevent overlapping Puppet runs
# - Uses --detailed-exitcodes (0=no changes, 2=changes applied, 1/4/6=error)
# - Logs execution and writes /var/lib/puppet-enforce/last_run.json for NRPE
# ==============================================================================
set -uo pipefail

MANIFEST="${1:-/etc/puppet/code/environments/production/manifests/site.pp}"
LOCK_FILE="/var/lock/puppet-enforce.lock"
LOG_FILE="/var/log/puppet-enforce.log"
STATE_DIR="/var/lib/puppet-enforce"
STATE_FILE="${STATE_DIR}/last_run.json"

mkdir -p "$STATE_DIR"
touch "$LOG_FILE"

if [ ! -f "$MANIFEST" ]; then
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [ERROR] Manifest not found: $MANIFEST" | tee -a "$LOG_FILE"
    exit 1
fi

PUPPET_BIN="$(command -v puppet 2>/dev/null || echo '/usr/bin/puppet')"
if [ ! -x "$PUPPET_BIN" ]; then
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [ERROR] Puppet binary not found." | tee -a "$LOG_FILE"
    exit 1
fi

# Acquire exclusive lock (wait up to 30s if another run is in progress)
exec 200>"$LOCK_FILE"
if ! flock -w 30 200; then
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [WARN] Could not acquire lock; another Puppet run is active." | tee -a "$LOG_FILE"
    exit 3
fi

START_TS="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
echo "${START_TS} [INFO] Starting Puppet enforcement on ${MANIFEST}" >> "$LOG_FILE"

set +e
OUTPUT=$("$PUPPET_BIN" apply --detailed-exitcodes "$MANIFEST" 2>&1)
RC=$?
set -e

END_TS="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
END_EPOCH="$(date -u +%s)"

echo "$OUTPUT" >> "$LOG_FILE"

STATUS="ERROR"
SUMMARY="Puppet failed with exit code ${RC}"
if [ "$RC" -eq 0 ]; then
    STATUS="OK"
    SUMMARY="Desired state verified (no drift)"
elif [ "$RC" -eq 2 ]; then
    STATUS="CHANGED"
    SUMMARY="Configuration drift detected and restored"
fi

echo "${END_TS} [INFO] Finished rc=${RC} status=${STATUS} summary=\"${SUMMARY}\"" >> "$LOG_FILE"

cat > "${STATE_FILE}.tmp" <<EOF
{
  "timestamp": "${END_TS}",
  "epoch": ${END_EPOCH},
  "exit_code": ${RC},
  "status": "${STATUS}",
  "summary": "${SUMMARY}"
}
EOF
mv "${STATE_FILE}.tmp" "$STATE_FILE"
chmod 0644 "$STATE_FILE"

# Return 0 for both 0 and 2 so systemd timer marks service successful
if [ "$RC" -eq 0 ] || [ "$RC" -eq 2 ]; then
    exit 0
fi
exit "$RC"
