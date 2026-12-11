#!/usr/bin/env bash
# ==============================================================================
# Single-Command Deployment Script (Control & Monitoring Server)
# Orchestrates: Terraform -> SSH Trust -> Ansible -> Puppet -> Nagios + NRPE
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="${SCRIPT_DIR}/terraform"
ANS_DIR="${SCRIPT_DIR}/ansible"
EVIDENCE_DIR="${SCRIPT_DIR}/evidence"
LOG_FILE="${EVIDENCE_DIR}/deploy.log"

mkdir -p "$EVIDENCE_DIR"

AUTO_APPROVE=false
SKIP_TF=false
for arg in "$@"; do
    case "$arg" in
        --auto-approve) AUTO_APPROVE=true ;;
        --skip-terraform) SKIP_TF=true ;;
        -h|--help)
            echo "Usage: $0 [--auto-approve] [--skip-terraform]"
            exit 0
            ;;
        *) echo "Unknown option: $arg"; exit 1 ;;
    esac
done

log() {
    echo "[$(date -u +"%Y-%m-%dT%H:%M:%SZ")] $*" | tee -a "$LOG_FILE"
}

TOTAL_START=$(date +%s)
log "=========================================================="
log " Starting DevOps Automated Deployment"
log "=========================================================="

# 1. Prerequisites check
for cmd in terraform ansible-playbook aws ssh ssh-keyscan curl; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        log "[ERROR] Required command not found: $cmd"
        exit 1
    fi
done

# 2. Verify AWS authentication
if ! aws sts get-caller-identity >/dev/null 2>&1; then
    log "[ERROR] AWS CLI is not authenticated. Run 'aws configure' first."
    exit 1
fi
log "[OK] AWS authentication verified."

# 3. Ensure Nagios UI password is provided securely (never hard-coded)
if [ -z "${NAGIOS_ADMIN_PASS:-}" ]; then
    read -r -s -p "Enter Nagios UI password for 'nagiosadmin' (min 8 chars): " NAGIOS_ADMIN_PASS
    echo ""
    export NAGIOS_ADMIN_PASS
fi
if [ "${#NAGIOS_ADMIN_PASS}" -lt 8 ]; then
    log "[ERROR] NAGIOS_ADMIN_PASS must be at least 8 characters."
    exit 1
fi

# 4. Terraform Provisioning
TF_START=$(date +%s)
if [ "$SKIP_TF" = false ]; then
    cd "$TF_DIR"
    log "[+] Formatting & initializing Terraform..."
    terraform fmt -check -recursive || terraform fmt -recursive
    terraform init -input=false
    terraform validate

    # Auto-detect Control Node IP for restricted SSH/NRPE if no tfvars exists
    TF_VAR_ARGS=()
    if [ ! -f "${TF_DIR}/terraform.tfvars" ]; then
        CTRL_IP=$(curl -s --max-time 5 https://checkip.amazonaws.com || true)
        if [ -n "$CTRL_IP" ]; then
            log "[+] Restricting SSH (22) & NRPE (5666) to Control Node IP: ${CTRL_IP}/32"
            TF_VAR_ARGS+=(-var "allowed_ssh_cidr=${CTRL_IP}/32" -var "control_node_cidr=${CTRL_IP}/32")
        fi
    fi

    log "[+] Generating Terraform plan..."
    terraform plan -out=tfplan "${TF_VAR_ARGS[@]}"

    if [ "$AUTO_APPROVE" = false ]; then
        read -r -p "Apply this Terraform plan? (yes/no): " CONFIRM
        if [ "$CONFIRM" != "yes" ]; then
            log "[ABORTED] Deployment cancelled by user."
            rm -f tfplan
            exit 0
        fi
    fi

    log "[+] Applying Terraform plan..."
    terraform apply -input=false tfplan
    rm -f tfplan
fi
TF_END=$(date +%s)
TF_DURATION=$((TF_END - TF_START))
log "[OK] Terraform phase completed in ${TF_DURATION}s."

# 5. Extract Target IP and Wait for SSH
cd "$TF_DIR"
if ! targets=$(terraform output -json web_servers 2>/dev/null | python3 -c 'import json, sys; print("\n".join(s["public_ip"] for s in json.load(sys.stdin)))' 2>/dev/null); then
    targets=$(terraform output -raw public_ip)
fi
mapfile -t TARGET_IPS <<< "$targets"
mkdir -p ~/.ssh
chmod 700 ~/.ssh
for TARGET_IP in "${TARGET_IPS[@]}"; do
    log "[+] Waiting for SSH on ${TARGET_IP}:22 (timeout 180s)..."
    SSH_READY=false
    for i in $(seq 1 36); do
        if ssh -i "${SCRIPT_DIR}/id_rsa" -o BatchMode=yes -o ConnectTimeout=5 -o StrictHostKeyChecking=accept-new "ubuntu@${TARGET_IP}" "echo ready" >/dev/null 2>&1; then
            SSH_READY=true
            break
        fi
        sleep 5
    done

    if [ "$SSH_READY" = false ]; then
        log "[ERROR] Timed out waiting for SSH on ${TARGET_IP}."
        exit 1
    fi
done

# 6. Run Ansible Playbook
ANS_START=$(date +%s)
chmod 755 "$ANS_DIR"
export ANSIBLE_CONFIG="${ANS_DIR}/ansible.cfg"
cd "$ANS_DIR"
log "[+] Checking Ansible inventory & playbook syntax..."
ansible-inventory -i inventory.ini --list >/dev/null
ansible-playbook -i inventory.ini --syntax-check playbook.yml

log "[+] Running Ansible playbook..."

ansible-playbook -i inventory.ini playbook.yml


ANS_END=$(date +%s)
ANS_DURATION=$((ANS_END - ANS_START))
log "[OK] Ansible phase completed in ${ANS_DURATION}s."

# 7. End-to-End Verification
for TARGET_IP in "${TARGET_IPS[@]}"; do
    log "[+] Verifying HTTP website on http://${TARGET_IP}/ ..."
    HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "http://${TARGET_IP}/" || true)
    if [ "$HTTP_CODE" != "200" ]; then
        log "[ERROR] Website returned HTTP ${HTTP_CODE} instead of 200."
        exit 1
    fi

    log "[+] Verifying NRPE checks from Control Node..."
    /usr/lib/nagios/plugins/check_nrpe -H "$TARGET_IP" -t 10
    /usr/lib/nagios/plugins/check_nrpe -H "$TARGET_IP" -c check_cpu_util
    /usr/lib/nagios/plugins/check_nrpe -H "$TARGET_IP" -c check_mem_util
    /usr/lib/nagios/plugins/check_nrpe -H "$TARGET_IP" -c check_disk_root
    /usr/lib/nagios/plugins/check_nrpe -H "$TARGET_IP" -c check_nginx_service
    /usr/lib/nagios/plugins/check_nrpe -H "$TARGET_IP" -c check_puppet_freshness
done

CTRL_PUB=$(curl -s --max-time 5 https://checkip.amazonaws.com || echo "<CONTROL_NODE_IP>")
TOTAL_END=$(date +%s)
TOTAL_DURATION=$((TOTAL_END - TOTAL_START))

log "=========================================================="
log " Deployment Complete! Total Time: ${TOTAL_DURATION}s"
log "   Terraform: ${TF_DURATION}s | Ansible: ${ANS_DURATION}s"
for TARGET_IP in "${TARGET_IPS[@]}"; do
    log "   Website URL:   http://${TARGET_IP}/"
    log "   NRPE Endpoint: ${TARGET_IP}:5666"
done
log "   Nagios UI URL: http://${CTRL_PUB}:8080/nagios/"
log "=========================================================="
