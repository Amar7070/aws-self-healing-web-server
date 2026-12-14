#!/usr/bin/env bash
# ==============================================================================
# Install deployment tools on the Ubuntu control node.
# Author: Amar Sahani | Reg. No.: 12326743 | Course: INT333
# Project: Automated Web Server Configuration and Monitoring System
# ==============================================================================
set -euo pipefail

echo "=========================================================="
echo " Setting up the control node"
echo "=========================================================="

# Update system
sudo apt-get update -y
sudo apt-get install -y curl gnupg lsb-release unzip git python3

# Install AWS CLI v2 if not present
if ! command -v aws &> /dev/null; then
    echo "[+] Installing AWS CLI v2..."
    curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
    unzip -q awscliv2.zip
    sudo ./aws/install
    rm -rf aws awscliv2.zip
fi

# Install Terraform if not present
if ! command -v terraform &> /dev/null; then
    echo "[+] Installing HashiCorp Terraform..."
    curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg
    echo "deb [signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | sudo tee /etc/apt/sources.list.d/hashicorp.list
    sudo apt-get update -y
    sudo apt-get install -y terraform
fi

# Install Ansible
if ! command -v ansible &> /dev/null; then
    echo "[+] Installing Ansible..."
    sudo apt-get install -y ansible
fi

echo "=========================================================="
echo " Control Node Bootstrap Complete!"
echo " Terraform: $(terraform version | head -n 1)"
echo " Ansible:   $(ansible --version | head -n 1)"
echo " AWS CLI:   $(aws --version)"
echo "=========================================================="
echo "If you need local AWS credentials, run 'aws configure'."
echo "Run './deploy.sh' to review the Terraform plan and deploy."
echo "=========================================================="

