#!/usr/bin/env bash
# Security validation tests (safe, non-destructive)
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJ_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
ROOT_DIR="$(cd "${PROJ_DIR}/.." && pwd)"
# shellcheck source=tests/lib.sh
source "${SCRIPT_DIR}/lib.sh"

echo "=== Security Tests ==="

# 1. No hard-coded Nagios password in playbook.yml
if grep -qE 'nagios_admin_pass:\s*["'\'']?[A-Za-z0-9!@#$%^&*]+["'\'']?$' "${PROJ_DIR}/ansible/playbook.yml" 2>/dev/null; then
    record_test "No hard-coded Nagios password" "Ensure no plaintext password in playbook.yml" "No hardcoded pass" "Found hardcoded password" "FAIL"
else
    record_test "No hard-coded Nagios password" "Ensure no plaintext password in playbook.yml" "No hardcoded pass" "Uses env lookup" "PASS"
fi

# 2. SSH host key checking enabled in ansible.cfg
if grep -qE '^\s*host_key_checking\s*=\s*True' "${PROJ_DIR}/ansible/ansible.cfg"; then
    record_test "Ansible host_key_checking" "Verify SSH host key checking is enabled" "host_key_checking = True" "Enabled" "PASS"
else
    record_test "Ansible host_key_checking" "Verify SSH host key checking is enabled" "host_key_checking = True" "Disabled or missing" "FAIL"
fi

# 3. NRPE dont_blame_nrpe=0 enforced in playbook
if grep -q 'dont_blame_nrpe=0' "${PROJ_DIR}/ansible/playbook.yml"; then
    record_test "NRPE argument restriction" "Ensure dont_blame_nrpe=0" "dont_blame_nrpe=0" "Configured" "PASS"
else
    record_test "NRPE argument restriction" "Ensure dont_blame_nrpe=0" "dont_blame_nrpe=0" "Missing" "FAIL"
fi

# 4. Sensitive files not tracked by Git
if command -v git >/dev/null 2>&1 && git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    TRACKED_SECRETS=$(git -C "$ROOT_DIR" ls-files | grep -E '\.(pem|key|tfstate)$|_accessKeys\.csv$|id_rsa$' || true)
    if [ -z "$TRACKED_SECRETS" ]; then
        record_test "Git secret hygiene" "No keys/state/CSV tracked by Git" "0 tracked secrets" "0 tracked secrets" "PASS"
    else
        record_test "Git secret hygiene" "No keys/state/CSV tracked by Git" "0 tracked secrets" "Found tracked secrets" "FAIL"
    fi
else
    record_test "Git secret hygiene" "No keys/state/CSV tracked by Git" "Git repo" "Git unavailable" "SKIP"
fi

# 5. Cleanup script preserves state on failure
if grep -q 'terraform.tfstate has been PRESERVED' "${PROJ_DIR}/cleanup.sh"; then
    record_test "Safe cleanup state preservation" "Preserve tfstate if destroy fails" "Preserves tfstate" "Verified in cleanup.sh" "PASS"
else
    record_test "Safe cleanup state preservation" "Preserve tfstate if destroy fails" "Preserves tfstate" "Missing guard" "FAIL"
fi

print_summary
