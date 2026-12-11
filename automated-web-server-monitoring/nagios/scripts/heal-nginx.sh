#!/usr/bin/env bash
# ==============================================================================
# Managed Web Server Local Self-Healing Script (/usr/local/sbin/heal-nginx.sh)
# Invoked ONLY via restricted SSH + sudo by Nagios event handler on Control Node.
# Restores desired Nginx configuration & running state using Puppet, then verifies HTTP 200.
# ==============================================================================
set -uo pipefail

LOCK_FILE="/var/lock/heal-nginx.lock"
LOG_FILE="/var/log/nagios-healing.log"

touch "$LOG_FILE"

exec 200>"$LOCK_FILE"
if ! flock -w 15 200; then
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [WARN] Another healing run is already in progress." | tee -a "$LOG_FILE"
    exit 1
fi

START_TS="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"
echo "${START_TS} [INFO] Starting Puppet-driven Nginx recovery..." | tee -a "$LOG_FILE"

if /usr/local/sbin/puppet-enforce.sh; then
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [INFO] Puppet enforcement completed." | tee -a "$LOG_FILE"
else
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [ERROR] Puppet enforcement failed." | tee -a "$LOG_FILE"
    exit 1
fi

# Verify HTTP availability on localhost
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 http://127.0.0.1/ || echo "000")
if [ "$HTTP_CODE" = "200" ]; then
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [OK] HTTP verification succeeded (status=${HTTP_CODE})." | tee -a "$LOG_FILE"
    exit 0
else
    echo "$(date -u +"%Y-%m-%dT%H:%M:%SZ") [ERROR] HTTP verification failed after Puppet run (status=${HTTP_CODE})." | tee -a "$LOG_FILE"
    exit 2
fi
