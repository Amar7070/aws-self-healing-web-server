# AWS Self-Healing Web Server

This project deploys Nginx on AWS EC2, monitors each web server, and restores service after a confirmed failure. By default, an existing Ubuntu control node manages one web server. You can add more web servers by changing one Terraform variable.

In a two-node test on December 6, 2026, the site returned HTTP 200 **76 seconds** after the test stopped Nginx. The project report records 24 passing checks, including recovery from a manual edit to the Nginx configuration. [View the test results](automated-web-server-monitoring/evidence/test-results.md)

## Architecture

| Component | Role |
| --- | --- |
| [Terraform](automated-web-server-monitoring/terraform/main.tf) | Creates the web servers, security group, and EC2 key pair. Writes the private key to `id_rsa` and the Ansible inventory to `ansible/inventory.ini`. |
| [Ansible](automated-web-server-monitoring/ansible/playbook.yml) | Configures both the control node and the web servers. Sets up Apache for the Nagios interface and a dedicated SSH key for recovery. |
| [Nagios Core and NRPE](automated-web-server-monitoring/nagios/configs/web-server.cfg) | Check HTTP, SSH, NRPE connectivity, CPU, memory, disk space, uptime, Nginx status, and time since the last Puppet run. |
| [Puppet](automated-web-server-monitoring/puppet/manifests/site.pp) | Keeps Nginx installed and running. Restores the configuration in `/etc/nginx/sites-available/default`. |
| [Nginx](automated-web-server-monitoring/website/) | Serves each web server's monitoring dashboard and `status.json` on port 80. |

### How recovery works

```mermaid
flowchart LR
    subgraph control["Control node"]
        N["Nagios Core"]
        H["Recovery handler"]
    end
    subgraph web["Managed web server"]
        W["Nginx"]
        R["NRPE agent"]
        P["Puppet"]
        T["5-minute timer"]
    end
    N -->|HTTP check| W
    N -->|Service and host metrics| R
    N -->|HARD CRITICAL| H
    H -->|Run recovery over SSH| P
    T --> P
    P -->|Restore configuration and service| W
```

When the HTTP or Nginx service check reaches `HARD CRITICAL` after repeated failures, the [Nagios event handler](automated-web-server-monitoring/nagios/scripts/restart-nginx.sh) connects to the affected server over SSH. The [recovery script](automated-web-server-monitoring/nagios/scripts/heal-nginx.sh) runs Puppet and checks that a local HTTP request returns 200.

The handler waits at least two minutes between attempts and allows up to three attempts per server in a 15-minute window. A separate [systemd timer](automated-web-server-monitoring/puppet/systemd/puppet-enforce.timer) runs Puppet every five minutes to correct configuration drift.

## Deploy from the control node

Use an existing x86-64 Ubuntu EC2 instance with Git, sudo access, and outbound internet access. Attach an IAM role or configure AWS credentials that can manage the project's EC2 instances, security group, and key pair. The example deploys one Ubuntu 24.04 `t3.micro` in Sydney (`ap-southeast-2`) using the region's default VPC and a default subnet with internet access. [Example IAM policy for Sydney](automated-web-server-monitoring/iam/control-node-sydney.json)

### First deployment

Run these commands on the control node. The bootstrap script installs the AWS CLI, Terraform, and Ansible. Ansible installs Puppet on each web server during deployment.

```bash
git clone https://github.com/Amar7070/aws-self-healing-web-server.git
cd aws-self-healing-web-server/automated-web-server-monitoring
./bootstrap-control-node.sh
```

If the control node needs local AWS credentials, run `aws configure`. With an IAM role attached, go straight to deployment.

```bash
./deploy.sh
```

The [deployment script](automated-web-server-monitoring/deploy.sh) checks AWS access and prompts for the `nagiosadmin` password (at least eight characters) unless you set `NAGIOS_ADMIN_PASS`. Review the Terraform plan and type `yes` to apply it. Ansible configures both nodes, then the script checks HTTP and NRPE on each web server and prints the dashboard URLs.

By default, `./deploy.sh` detects the control node's public IPv4 address and limits SSH (port 22) and NRPE (port 5666) to that address. HTTP (port 80) is public. If detection fails, deployment stops before planning.

### Optional settings

For a different server count or manual network settings, use `terraform/terraform.tfvars`. If you don't have one yet, copy the [example](automated-web-server-monitoring/terraform/terraform.tfvars.example) from `automated-web-server-monitoring/`.

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
```

- **Network access** — The settings file disables automatic IP detection for Terraform. Replace both sample addresses (`allowed_ssh_cidr` and `control_node_cidr`) with the control node's public outbound IPv4 address followed by `/32`. You can look it up with `curl -4 -fsS https://checkip.amazonaws.com`.
- **Server count** — Set `web_server_count = 2` for two web servers. Reducing the count destroys the highest-numbered servers first.

Run `./deploy.sh` again to apply the changes and update Nagios. Keep credentials out of Git. The repository's [.gitignore](.gitignore) excludes the generated private key, Terraform state, and your local `terraform.tfvars`.

## Inspect a deployment

Each dashboard shows CPU, memory, root disk usage, uptime, Nginx health, and time since the last Puppet run. The control node updates each server's `status.json` every minute.

| What you need | Where to find it |
| --- | --- |
| Instance IDs and addresses for all managed servers | `terraform -chdir=terraform output web_servers` |
| First server's public IP | `terraform -chdir=terraform output -raw public_ip` |
| Connectivity, service health, and recent recovery attempts | `./status.sh` |
| A server's dashboard and underlying data | `http://<web-server-ip>/` and `http://<web-server-ip>/status.json` |
| Nagios service states and check history | `http://localhost:8080/nagios/` on the control node, using `nagiosadmin` |
| Deployment log | `evidence/deploy.log` on the control node |

To view Nagios from your own computer, forward port 8080 through your usual SSH connection to the control node, then open the localhost URL in your browser.

## Run the tests

After deployment, run the [test suite](automated-web-server-monitoring/tests/run-tests.sh) manually. The default mode checks security settings, Terraform, Ansible, the website, Nagios, NRPE, and Puppet without stopping Nginx.

```bash
./tests/run-tests.sh
```

**Use disruptive mode only in a test environment.** It adds a comment to the Nginx configuration, checks that Puppet removes it, then stops Nginx and measures how long it takes for HTTP 200 to return. The remote tests target the first managed server.

```bash
./tests/run-tests.sh --disruptive
```

Each run overwrites `evidence/test-results.md`. Save a copy of the previous report first if you need it for your demonstration.

## Clean up

```bash
./cleanup.sh
```

The [cleanup script](automated-web-server-monitoring/cleanup.sh) previews the Terraform-managed resources, including the web servers. Type `yes` to destroy them. The original control node remains running. If destruction fails, the script preserves the Terraform state so you can correct the error and retry.

---

**INT333 DevOps · CA3** · Amar Sahani · Registration No. 12326743 · Roll No. 67

*Automated Cloud Infrastructure Deployment, Monitoring and Self-Healing System Using Terraform, Ansible, Puppet, Nagios Core and NRPE*
