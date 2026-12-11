#!/usr/bin/env bash
# ==============================================================================
# Safe Infrastructure Cleanup Script
# - Previews destruction plan
# - Requires explicit 'yes' confirmation
# - Preserves terraform.tfstate if terraform destroy fails!
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="${SCRIPT_DIR}/terraform"
ANS_DIR="${SCRIPT_DIR}/ansible"

echo "=========================================================="
echo " WARNING: AWS Infrastructure Destruction"
echo "=========================================================="

if [ ! -d "$TF_DIR" ] || [ ! -f "${TF_DIR}/terraform.tfstate" ]; then
    echo "[-] No terraform.tfstate found in ${TF_DIR}. Nothing to destroy."
    exit 0
fi

cd "$TF_DIR"
echo "Managed web servers:"
if ! terraform output web_servers 2>/dev/null; then
    terraform output instance_id 2>/dev/null || echo "Instance ID unavailable"
    terraform output public_ip 2>/dev/null || echo "Public IP unavailable"
fi
echo ""
echo "[+] Generating destruction plan..."
terraform plan -destroy

echo ""
read -r -p "Type 'yes' to permanently destroy these Terraform-managed resources: " CONFIRM
if [ "$CONFIRM" != "yes" ]; then
    echo "[ABORTED] Cleanup cancelled. No resources were destroyed."
    exit 0
fi

echo "[+] Running terraform destroy..."
if ! terraform destroy -auto-approve; then
    echo "=========================================================="
    echo " [ERROR] terraform destroy FAILED!"
    echo " terraform.tfstate has been PRESERVED so resources are not orphaned."
    echo " Fix the error and re-run ./cleanup.sh."
    echo "=========================================================="
    exit 1
fi

echo "[+] Terraform destroy succeeded. Cleaning local generated runtime files..."
rm -f "${SCRIPT_DIR}/id_rsa"
rm -f "${ANS_DIR}/inventory.ini"
rm -f "${TF_DIR}/tfplan"*
rm -f "${ANS_DIR}"/*.retry 2>/dev/null || true

echo "=========================================================="
echo " Cleanup Complete! AWS resources destroyed safely."
echo "=========================================================="
