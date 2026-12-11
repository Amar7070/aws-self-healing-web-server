#!/usr/bin/env bash
# Infrastructure & Deployment validation tests (non-destructive)
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=tests/lib.sh
source "${SCRIPT_DIR}/lib.sh"

echo "=== Deployment & Infrastructure Tests ==="

# 1. Terraform fmt & validate
if command -v terraform >/dev/null 2>&1; then
    if terraform -chdir="${PROJ_DIR}/terraform" fmt -check -recursive >/dev/null 2>&1; then
        record_test "Terraform fmt" "Check Terraform formatting" "Exit 0" "Formatted cleanly" "PASS"
    else
        record_test "Terraform fmt" "Check Terraform formatting" "Exit 0" "Formatting drift" "FAIL"
    fi

    if [ -d "${PROJ_DIR}/terraform/.terraform" ]; then
        if terraform -chdir="${PROJ_DIR}/terraform" validate >/dev/null 2>&1; then
            record_test "Terraform validate" "Validate HCL configuration" "Valid" "Configuration valid" "PASS"
        else
            record_test "Terraform validate" "Validate HCL configuration" "Valid" "Validation failed" "FAIL"
        fi
    else
        record_test "Terraform validate" "Validate HCL configuration" "Valid" "Not initialized (.terraform missing)" "SKIP"
    fi
else
    record_test "Terraform checks" "Run fmt & validate" "terraform installed" "terraform not installed locally" "SKIP"
fi

# 2. Ansible syntax check
if command -v ansible-playbook >/dev/null 2>&1; then
    if (cd "${PROJ_DIR}/ansible" && ANSIBLE_CONFIG="${PROJ_DIR}/ansible/ansible.cfg" ansible-playbook -i inventory.ini.example --syntax-check playbook.yml >/dev/null 2>&1); then
        record_test "Ansible syntax-check" "Validate playbook.yml syntax" "Exit 0" "Syntax valid" "PASS"
    else
        record_test "Ansible syntax-check" "Validate playbook.yml syntax" "Exit 0" "Syntax error" "FAIL"
    fi
else
    record_test "Ansible syntax-check" "Validate playbook.yml syntax" "ansible-playbook installed" "ansible-playbook not installed locally" "SKIP"
fi

# 3. Live Website & status.json check (if provisioned)
if [ -f "${PROJ_DIR}/terraform/terraform.tfstate" ] && command -v terraform >/dev/null 2>&1; then
    TARGET_IP=$(terraform -chdir="${PROJ_DIR}/terraform" output -raw public_ip 2>/dev/null || echo "")
    if [ -n "$TARGET_IP" ]; then
        CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "http://${TARGET_IP}/" || echo "000")
        if [ "$CODE" = "200" ]; then
            record_test "Website HTTP 200" "Verify Nginx serves dashboard" "HTTP 200" "HTTP ${CODE}" "PASS"
        else
            record_test "Website HTTP 200" "Verify Nginx serves dashboard" "HTTP 200" "HTTP ${CODE}" "FAIL"
        fi

        JSON_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 5 "http://${TARGET_IP}/status.json" || echo "000")
        if [ "$JSON_CODE" = "200" ]; then
            record_test "Dashboard status.json" "Verify live status.json endpoint" "HTTP 200" "HTTP ${JSON_CODE}" "PASS"
        else
            record_test "Dashboard status.json" "Verify live status.json endpoint" "HTTP 200" "HTTP ${JSON_CODE}" "FAIL"
        fi
    else
        record_test "Live Website" "Verify provisioned target" "Target IP" "No public_ip in state" "SKIP"
    fi
else
    record_test "Live Website" "Verify provisioned target" "Provisioned EC2" "No terraform.tfstate" "SKIP"
fi

print_summary
