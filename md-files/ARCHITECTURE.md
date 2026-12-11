# Architecture

```mermaid
flowchart LR
    subgraph CTRL["Control & Monitoring Server (AWS EC2)"]
        TF["Terraform"]
        ANS["Ansible"]
        NAG["Nagios Core + Apache2 (:8080)"]
        NRPE_C["check_nrpe Client"]
        HEAL["restart-nginx.sh (HARD CRITICAL)"]
    end

    subgraph WEB["Managed Web Server (AWS EC2 t3.micro)"]
        NGX["Nginx (:80) + Live Dashboard"]
        PUP["Puppet + systemd timer (5 min)"]
        NRPE_S["nagios-nrpe-server (:5666)"]
        HEAL_T["heal-nginx.sh (Restricted sudo)"]
    end

    TF -->|"Provisions EC2 + SG + inventory.ini"| WEB
    ANS -->|"Configures both nodes over SSH"| CTRL
    ANS -->|"Configures both nodes over SSH"| WEB
    NAG -->|"HTTP :80 & SSH :22"| NGX
    NRPE_C -->|"TCP 5666 (restricted CIDR)"| NRPE_S
    HEAL -->|"Restricted SSH key"| HEAL_T
    HEAL_T -->|"puppet apply site.pp"| PUP
    PUP -->|"Enforces package, config & service"| NGX
```

## Responsibilities
| Component | Owns |
|---|---|
| **Terraform** | Managed Web Server EC2 (`t3.micro`), restricted Security Group (22, 5666 to Control Node; 80 public), `id_rsa`, `ansible/inventory.ini`. |
| **Ansible** | Configures Control Node (Nagios Core, Apache2 `:8080`, `check_nrpe`, healing key) and Managed Server (Puppet, Nginx, dashboard files, NRPE server + plugins). |
| **Puppet** | Desired-state enforcement for `nginx` package, `/etc/nginx/sites-available/default`, and `nginx` service via 5-minute systemd timer (`puppet-enforce.timer`). |
| **Nagios Core + NRPE** | External checks (`check_http`, `check_ssh`) + internal NRPE checks (`check_cpu_util`, `check_mem_util`, `check_disk_root`, `check_nginx_service`, `check_puppet_freshness`, `check_uptime`). |
| **Self-Healing** | Triggers only on `HARD CRITICAL` with `flock`, 120s cooldown, max 3 attempts/15 min, restricted SSH key, and HTTP 200 verification. |
| **Website Dashboard** | Static HTML/CSS/JS reading sanitized `status.json` pushed every 60s from Nagios `status.dat`. |

## Security Controls
- No hard-coded passwords (`NAGIOS_ADMIN_PASS` via environment variable).
- SSH (`22`) and NRPE (`5666`) restricted to Control Node IP (`/32`).
- `dont_blame_nrpe=0` (no arbitrary remote command arguments).
- `host_key_checking = True` in `ansible.cfg` with `ssh-keyscan`.
- Restricted sudoers for healing and `status.json` updates only.
