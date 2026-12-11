#!/usr/bin/env bash
# ==============================================================================
# Sanitized Dashboard Status Generator (Control & Monitoring Server)
# Reads authoritative Nagios status.dat + healing history, writes status.json,
# and pushes it to /var/www/html/status.json on the Managed Web Server.
# Never exposes credentials, private keys, or internal secrets.
# ==============================================================================
set -uo pipefail

TARGET_HOST="${1:-}"
SSH_KEY="${2:-/etc/nagios4/keys/nagios_heal_key}"
STATUS_DAT="/var/lib/nagios4/status.dat"
HISTORY_FILE="/var/lib/nagios-healing/history.log"
HOST_NAME="${3:-devops-web-server}"
if [[ $HOST_NAME =~ ^devops-web-server-[0-9]+$ ]]; then
    HISTORY_FILE="/var/lib/nagios-healing/${HOST_NAME}.history.log"
fi
OUT_JSON=$(mktemp) || exit 1
trap 'rm -f "$OUT_JSON"' EXIT

python3 - "$STATUS_DAT" "$HISTORY_FILE" "$OUT_JSON" "$HOST_NAME" <<'PYEOF'
import json
import os
import re
import sys
import time
from datetime import datetime, timezone

status_dat_path, history_path, out_path, host_name = sys.argv[1:5]

def parse_nagios_status(path):
    services = {}
    host_state = "UNKNOWN"
    if not os.path.exists(path):
        return host_state, services

    current_type = None
    block = {}
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for raw in f:
            line = raw.strip()
            if line.endswith("{"):
                current_type = line.split()[0]
                block = {}
            elif line == "}":
                if current_type == "hoststatus" and block.get("host_name") == host_name:
                    st = int(block.get("current_state", 3))
                    host_state = {0: "UP", 1: "DOWN", 2: "UNREACHABLE"}.get(st, "UNKNOWN")
                elif current_type == "servicestatus" and block.get("host_name") == host_name:
                    desc = block.get("service_description", "")
                    st = int(block.get("current_state", 3))
                    state_str = {0: "OK", 1: "WARNING", 2: "CRITICAL", 3: "UNKNOWN"}.get(st, "UNKNOWN")
                    services[desc] = {
                        "state": state_str,
                        "output": block.get("plugin_output", ""),
                        "last_check": int(block.get("last_check", 0) or 0),
                    }
                current_type = None
                block = {}
            elif "=" in line and current_type:
                k, v = line.split("=", 1)
                block[k.strip()] = v.strip()
    return host_state, services

def extract_pct(output):
    m = re.search(r"(\d+(?:\.\d+)?)%", output or "")
    return float(m.group(1)) if m else None

def extract_disk_pct(output):
    # check_disk outputs e.g. "DISK OK - free space: / 15200 MB (82% inode=98%):" -> free %
    m = re.search(r"\((\d+)%", output or "")
    if m:
        free_pct = float(m.group(1))
        return round(100.0 - free_pct, 1)
    return None

def extract_http_ms(output):
    m = re.search(r"in\s+(\d+(?:\.\d+)?)\s+second", output or "")
    return round(float(m.group(1)) * 1000, 1) if m else None

def parse_history(path):
    events = []
    if not os.path.exists(path):
        return events
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            parts = line.split("|", 3)
            if len(parts) == 4:
                events.append({
                    "timestamp": parts[0],
                    "outcome": parts[1],
                    "duration_sec": int(parts[2]) if parts[2].isdigit() else 0,
                    "message": parts[3],
                })
    return events[-10:]

host_state, services = parse_nagios_status(status_dat_path)
history = parse_history(history_path)

http_svc = services.get("HTTP Web Server Availability", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
nrpe_svc = services.get("NRPE Agent Connectivity", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
cpu_svc = services.get("CPU Utilization", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
mem_svc = services.get("Memory Utilization", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
disk_svc = services.get("Disk Utilization", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
nginx_svc = services.get("Nginx Service Status", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
puppet_svc = services.get("Puppet Execution Freshness", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
ssh_svc = services.get("SSH Connectivity", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})
uptime_svc = services.get("Server Uptime", {"state": "UNKNOWN", "output": "Waiting for Nagios check"})

# Overall health
states = [s["state"] for s in [http_svc, nrpe_svc, nginx_svc, cpu_svc, mem_svc, disk_svc]]
if "CRITICAL" in states or host_state == "DOWN":
    overall = "CRITICAL"
elif "WARNING" in states:
    overall = "WARNING"
elif all(s == "OK" for s in states):
    overall = "HEALTHY"
else:
    overall = "UNKNOWN"

# Recovery metrics
attempts = [e for e in history if e["outcome"] in ("SUCCESS", "FAILED")]
successes = [e for e in attempts if e["outcome"] == "SUCCESS"]
mttr = round(sum(e["duration_sec"] for e in successes) / len(successes), 2) if successes else None
success_rate = round((len(successes) / len(attempts)) * 100, 1) if attempts else None

payload = {
    "generated_at": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "generated_epoch": int(time.time()),
    "source": "Nagios Core + NRPE",
    "overall_health": overall,
    "host_state": host_state,
    "resources": {
        "cpu_percent": extract_pct(cpu_svc["output"]),
        "cpu_state": cpu_svc["state"],
        "cpu_detail": cpu_svc["output"],
        "memory_percent": extract_pct(mem_svc["output"]),
        "memory_state": mem_svc["state"],
        "memory_detail": mem_svc["output"],
        "disk_percent": extract_disk_pct(disk_svc["output"]),
        "disk_state": disk_svc["state"],
        "disk_detail": disk_svc["output"],
        "uptime": uptime_svc["output"],
    },
    "services": {
        "http": {"state": http_svc["state"], "response_ms": extract_http_ms(http_svc["output"]), "detail": http_svc["output"]},
        "nginx": {"state": nginx_svc["state"], "detail": nginx_svc["output"]},
        "nrpe": {"state": nrpe_svc["state"], "detail": nrpe_svc["output"]},
        "ssh": {"state": ssh_svc["state"], "detail": ssh_svc["output"]},
        "puppet": {"state": puppet_svc["state"], "detail": puppet_svc["output"]},
    },
    "recovery": {
        "total_attempts": len(attempts),
        "successful_attempts": len(successes),
        "success_rate_percent": success_rate,
        "mttr_seconds": mttr,
        "last_event": history[-1] if history else None,
        "history": list(reversed(history)),
    },
}

with open(out_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
PYEOF

if [ -n "$TARGET_HOST" ] && [ -f "$SSH_KEY" ] && [ -f "$OUT_JSON" ]; then
    scp -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "$OUT_JSON" "ubuntu@${TARGET_HOST}:/tmp/status.json.new" >/dev/null 2>&1 \
        && ssh -i "$SSH_KEY" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "ubuntu@${TARGET_HOST}" "sudo mv /tmp/status.json.new /var/www/html/status.json && sudo chmod 0644 /var/www/html/status.json" >/dev/null 2>&1 || true
fi
