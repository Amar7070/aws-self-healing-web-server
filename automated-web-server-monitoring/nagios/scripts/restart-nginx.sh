#!/usr/bin/env bash
# ==============================================================================
# Nagios Event Handler (Control & Monitoring Server): Controlled Self-Healing
# Parameters passed by Nagios:
#   $1 = SERVICESTATE (OK, WARNING, UNKNOWN, CRITICAL)
#   $2 = SERVICESTATETYPE (SOFT, HARD)
#   $3 = SERVICEATTEMPT (1, 2, 3...)
#   $4 = HOSTADDRESS (Target Managed Web Server IP)
#
# Safeguards:
#   - Triggers ONLY on confirmed HARD CRITICAL state (ignores SOFT & WARNING)
#   - Prevents overlapping runs via flock
#   - Enforces cooldown (120s) and max attempts (3 per 15 min window)
#   - Uses dedicated restricted SSH key to invoke /usr/local/sbin/heal-nginx.sh
#   - Logs outcomes and timestamps for MTTR/recovery tracking
# ==============================================================================
set -uo pipefail

STATE="${1:-UNKNOWN}"
STATETYPE="${2:-SOFT}"
ATTEMPT="${3:-0}"
TARGET_HOST="${4:-}"

LOCK_FILE="/var/lock/nagios-event-heal.lock"
STATE_DIR="/var/lib/nagios-healing"
STATE_FILE="${STATE_DIR}/cooldown.state"
LOG_FILE="/var/log/nagios-healing.log"
HISTORY_FILE="${STATE_DIR}/history.log"
if [[ ${5:-devops-web-server} =~ ^devops-web-server-[0-9]+$ ]]; then
    LOCK_FILE="${STATE_DIR}/$5.lock"
    STATE_FILE="${STATE_DIR}/$5.state"
    HISTORY_FILE="${STATE_DIR}/$5.history.log"
fi
HEAL_KEY="/etc/nagios4/keys/nagios_heal_key"

COOLDOWN_SECS=120
WINDOW_SECS=900
MAX_ATTEMPTS=3

mkdir -p "$STATE_DIR"
touch "$LOG_FILE" "$HISTORY_FILE"

NOW_TS="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
NOW_EPOCH="$(date -u +%s)"

log_msg() {
    echo "${NOW_TS} $1" >> "$LOG_FILE"
    logger -t nagios-event-handler "$1"
}

log_msg "Event received: host=${TARGET_HOST} state=${STATE} type=${STATETYPE} attempt=${ATTEMPT}"

# Only heal on confirmed HARD CRITICAL
if [ "$STATE" != "CRITICAL" ] || [ "$STATETYPE" != "HARD" ]; then
    if [ "$STATE" = "OK" ] && [ "$STATETYPE" = "HARD" ]; then
        log_msg "Service recovered (HARD OK)."
    fi
    exit 0
fi

if [ -z "$TARGET_HOST" ]; then
    log_msg "[ERROR] Missing HOSTADDRESS argument; cannot trigger remote healing."
    exit 1
fi

if [ ! -f "$HEAL_KEY" ]; then
    log_msg "[ERROR] Restricted healing SSH key not found at ${HEAL_KEY}."
    exit 1
fi

exec 200>"$LOCK_FILE"
if ! flock -n 200; then
    log_msg "[SKIP] Another recovery handler is already running."
    exit 0
fi

# Read cooldown & attempt window state
LAST_HEAL_EPOCH=0
WINDOW_START_EPOCH="$NOW_EPOCH"
ATTEMPT_COUNT=0

if [ -f "$STATE_FILE" ]; then
    # shellcheck source=/dev/null
    source "$STATE_FILE"
fi

# Reset window if expired
if [ $((NOW_EPOCH - WINDOW_START_EPOCH)) -ge "$WINDOW_SECS" ]; then
    WINDOW_START_EPOCH="$NOW_EPOCH"
    ATTEMPT_COUNT=0
fi

# Check cooldown
SINCE_LAST=$((NOW_EPOCH - LAST_HEAL_EPOCH))
if [ "$LAST_HEAL_EPOCH" -gt 0 ] && [ "$SINCE_LAST" -lt "$COOLDOWN_SECS" ]; then
    log_msg "[COOLDOWN] Skipping recovery (${SINCE_LAST}s since last attempt < ${COOLDOWN_SECS}s cooldown)."
    echo "${NOW_TS}|COOLDOWN_SKIPPED|0|Cooldown active (${SINCE_LAST}s)" >> "$HISTORY_FILE"
    exit 0
fi

# Check max attempts
if [ "$ATTEMPT_COUNT" -ge "$MAX_ATTEMPTS" ]; then
    log_msg "[ESCALATED] Max recovery attempts (${MAX_ATTEMPTS} in ${WINDOW_SECS}s) reached. Manual intervention required."
    echo "${NOW_TS}|ESCALATED|0|Max attempts (${MAX_ATTEMPTS}) reached" >> "$HISTORY_FILE"
    exit 2
fi

# Update state before executing
ATTEMPT_COUNT=$((ATTEMPT_COUNT + 1))
cat > "$STATE_FILE" <<EOF
LAST_HEAL_EPOCH=${NOW_EPOCH}
WINDOW_START_EPOCH=${WINDOW_START_EPOCH}
ATTEMPT_COUNT=${ATTEMPT_COUNT}
EOF

log_msg "[HEALING] Attempt ${ATTEMPT_COUNT}/${MAX_ATTEMPTS} on ${TARGET_HOST} via restricted SSH..."

START_RUN=$(date +%s)
set +e
SSH_OUT=$(ssh -i "$HEAL_KEY" -o BatchMode=yes -o ConnectTimeout=10 -o StrictHostKeyChecking=accept-new "ubuntu@${TARGET_HOST}" "sudo /usr/local/sbin/heal-nginx.sh" 2>&1)
RC=$?
set -e
END_RUN=$(date +%s)
DURATION=$((END_RUN - START_RUN))

if [ "$RC" -eq 0 ]; then
    log_msg "[SUCCESS] Self-healing succeeded on ${TARGET_HOST} in ${DURATION}s."
    echo "${NOW_TS}|SUCCESS|${DURATION}|Restored Nginx via Puppet (attempt ${ATTEMPT_COUNT})" >> "$HISTORY_FILE"
    exit 0
else
    log_msg "[FAILED] Self-healing failed (rc=${RC}, duration=${DURATION}s): ${SSH_OUT}"
    echo "${NOW_TS}|FAILED|${DURATION}|Recovery failed rc=${RC}" >> "$HISTORY_FILE"
    exit 1
fi
