# AWS Self-Healing Web Server

This project deploys Nginx on AWS EC2 and restores it when a service check fails. An existing Ubuntu control node runs Terraform, Ansible, and Nagios Core. Each managed web server runs Nginx, serves its own status dashboard, and uses Puppet to keep its configuration and service in the desired state.

In a two-node test on December 6, 2026, the site returned HTTP 200 **76 seconds** after the test stopped Nginx. The project report records 24 passing checks, including recovery from a manual edit to the Nginx configuration. [View the test results](automated-web-server-monitoring/evidence/test-results.md)

## How recovery works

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

Nagios checks both the HTTP response and the Nginx service. When either reaches `HARD CRITICAL` after repeated failures, the recovery handler invokes Puppet on the affected server and verifies that a local request returns HTTP 200. The handler waits at least two minutes between attempts and allows up to three attempts per server in a 15-minute window. Between incidents, the Puppet timer corrects configuration drift every five minutes.

The dashboard shows CPU, memory, root disk usage, uptime, Nginx health, and time since the last Puppet run. The control node publishes a fresh `status.json` to each web server every minute. [Architecture and component responsibilities](md-files/ARCHITECTURE.md)

## Deploy from the control node

Use an existing x86-64 Ubuntu EC2 instance with Git, sudo access, and outbound internet access. Attach an IAM role or configure AWS credentials that can manage the project's EC2 instances, security group, and key pair. The example deploys one Ubuntu 24.04 `t3.micro` in Sydney (`ap-southeast-2`) using the region's default VPC and a default subnet with internet access. [Example IAM policy for Sydney](automated-web-server-monitoring/iam/control-node-sydney.json)

**1. Clone the project, install the tools, and check your AWS identity.** Run these commands on the control node.

```bash
git clone https://github.com/Amar7070/aws-self-healing-web-server.git
cd aws-self-healing-web-server/automated-web-server-monitoring
./bootstrap-control-node.sh
aws sts get-caller-identity
```

**2. Configure network access.** Copy the example settings and look up the control node's public outbound IPv4 address.

```bash
cp terraform/terraform.tfvars.example terraform/terraform.tfvars
curl -4 -fsS https://checkip.amazonaws.com
```

Edit `terraform/terraform.tfvars`. Replace both sample `203.0.113.10/32` values with the address printed above followed by `/32`. These settings limit SSH (port 22) and NRPE (port 5666) to the control node. HTTP (port 80) is public. Set `web_server_count` if you want more than one server.

**3. Review the plan and deploy.**

```bash
./deploy.sh
```

The script prompts for the `nagiosadmin` password (at least eight characters), shows the Terraform plan, and waits for `yes` before creating AWS resources. Ansible then configures both the control node and the managed servers. At the end, the script checks HTTP and NRPE on each server and prints the dashboard URLs.

## Inspect a deployment

Run the following from `automated-web-server-monitoring/` on the control node.

| What you need | Where to find it |
| --- | --- |
| Instance IDs and addresses for all managed servers | `terraform -chdir=terraform output web_servers` |
| Connectivity, service health, and recent recovery attempts | `./status.sh` |
| A server's dashboard and underlying data | `http://<web-server-ip>/` and `http://<web-server-ip>/status.json` |
| Nagios service states and check history | `http://localhost:8080/nagios/` on the control node, using `nagiosadmin` |
| Deployment log | `evidence/deploy.log` on the control node |

To view Nagios from your own computer, forward port 8080 through your usual SSH connection to the control node, then open the localhost URL in your browser.

## Test and clean up

Run `./tests/run-tests.sh` after deployment for the non-disruptive checks. To demonstrate recovery in a test environment, run `./tests/run-tests.sh --disruptive`. That mode changes the Nginx configuration and stops Nginx on the first managed server. The runner writes its results to `evidence/test-results.md`. [Test suite and acceptance checks](md-files/TESTING.md)

When you finish, run `./cleanup.sh` from the control node. It previews the Terraform-managed resources, including the web servers, and asks for confirmation before destroying them. Manage the original control node separately. If destruction fails, the script preserves the Terraform state so you can correct the error and retry.

---

Developed by **Amar Sahani** for **INT333 DevOps**.
