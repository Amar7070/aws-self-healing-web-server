# Automated Cloud Infrastructure Deployment, Monitoring and Self-Healing System

**Author:** Amar Sahani | **Reg. No.:** 12326743 | **Roll No.:** 67 | **Course:** INT333 — DevOps  
**Project:** Automated Cloud Infrastructure Deployment, Monitoring and Self-Healing System Using Terraform, Ansible, Puppet, Nagios Core and NRPE

---

## 1. Two-Node Architecture

```text
Control & Monitoring Server (Existing EC2)
 ├── Terraform (provisions Managed Web Server + restricted SG + inventory)
 ├── Ansible (configures both nodes idempotently over SSH)
 ├── Nagios Core + Apache2 (:8080) + check_nrpe
 └── Controlled Self-Healing Handler (restricted SSH -> heal-nginx.sh)
        │
        │  TCP 5666 (NRPE), TCP 80 (HTTP), TCP 22 (SSH)
        v
Managed Web Server (AWS EC2 t3.micro, Ubuntu 24.04)
 ├── Nginx (:80) serving live HTML/CSS/JS dashboard
 ├── Puppet (site.pp + systemd timer every 5 min for drift correction)
 └── nagios-nrpe-server (:5666) + custom plugins (CPU, Mem, Disk, Nginx, Puppet, Uptime)
```

### Tool Responsibilities
| Tool | Dedicated Responsibility |
|---|---|
| **Terraform** | Provisions Managed Web Server EC2, restricts SSH (22) & NRPE (5666) to Control Node IP, generates `id_rsa` and `ansible/inventory.ini`. |
| **Ansible** | Configures Managed Web Server (Puppet, Nginx, website, NRPE) and Control Node (Nagios Core, Apache2 on 8080, NRPE client, healing keys). |
| **Puppet** | Desired-state engine: enforces `nginx` package, `/etc/nginx/sites-available/default`, and running `nginx` service every 5 minutes via systemd timer. |
| **Nagios Core + NRPE** | Monitors HTTP, SSH, NRPE, CPU, Memory, Disk, Nginx service, Puppet freshness, and Uptime; triggers Puppet self-healing on HARD CRITICAL. |
| **Nginx** | Serves the live HTML/CSS/JS monitoring dashboard on port 80. |
| **Git** | Tracks source code, playbooks, manifests, tests, and evidence without committing secrets or state. |

---

## 2. Quick Start (On Control & Monitoring EC2)

### Prerequisites
Run once on a fresh Control Node EC2:
```bash
./bootstrap-control-node.sh
aws configure
```

### Single-Command Deployment

To manage two web servers, set `web_server_count = 2` in your existing `terraform/terraform.tfvars`, alongside your control-node CIDR settings. The default is one. Preview count changes with `terraform plan`. Decreasing the count removes the highest-numbered servers. After apply, `terraform output web_servers` lists every instance. Rerun the Ansible playbook after resizing to update Nagios. The original scalar outputs and disruptive demo test select the first server.

```bash
cd automated-web-server-monitoring
export NAGIOS_ADMIN_PASS="YourStrongPasswordHere"
./deploy.sh
```

### Check Live Status
```bash
./status.sh
```

### Run Automated Tests
```bash
# Safe / non-destructive checks
./tests/run-tests.sh

# Full end-to-end checks (includes Puppet drift test & Nginx stop/heal test)
./tests/run-tests.sh --disruptive
```

### Safe Cleanup
```bash
./cleanup.sh
```
Preserves `terraform.tfstate` if `terraform destroy` fails so AWS resources are never orphaned.
