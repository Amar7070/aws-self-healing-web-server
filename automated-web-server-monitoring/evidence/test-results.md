# Verified Automated Test Results

**Execution Timestamp (UTC):** 2026-12-06T14:57:36Z – 2026-12-06T14:59:29Z  
**Environment:** Two-Node AWS EC2 (`Control & Monitoring Node`: `13.127.198.156`, `Managed Web Server`: `13.127.9.137`, Instance ID: `i-0c557cfa58753ddbf`)  
**Mode:** Full End-to-End (`./tests/run-tests.sh --disruptive`) + Local Git Hygiene Check

| Test Name | Objective | Expected Result | Actual Result | Status | Timestamp (UTC) |
|---|---|---|---|---|---|
| No hard-coded Nagios password | Ensure no plaintext password in playbook.yml | No hardcoded pass | Uses `NAGIOS_ADMIN_PASS` env lookup | **PASS** | 2026-12-06T14:57:36Z |
| Ansible host_key_checking | Verify SSH host key checking is enabled | `host_key_checking = True` | Enabled | **PASS** | 2026-12-06T14:57:36Z |
| NRPE argument restriction | Ensure `dont_blame_nrpe=0` | `dont_blame_nrpe=0` | Configured | **PASS** | 2026-12-06T14:57:36Z |
| Git secret hygiene (local) | No keys/state/CSV tracked by Git | 0 tracked secrets | 0 tracked secrets | **PASS** | 2026-12-06T05:13:53Z |
| Safe cleanup state preservation | Preserve tfstate if destroy fails | Preserves tfstate | Verified in `cleanup.sh` | **PASS** | 2026-12-06T14:57:36Z |
| Terraform fmt | Check Terraform formatting | Exit 0 | Formatted cleanly | **PASS** | 2026-12-06T14:57:36Z |
| Terraform validate | Validate HCL configuration | Valid | Configuration valid | **PASS** | 2026-12-06T14:57:46Z |
| Ansible syntax-check | Validate `playbook.yml` syntax | Exit 0 | Syntax valid | **PASS** | 2026-12-06T14:57:48Z |
| Website HTTP 200 | Verify Nginx serves dashboard | HTTP 200 | HTTP 200 | **PASS** | 2026-12-06T14:57:53Z |
| Dashboard status.json | Verify live `status.json` endpoint | HTTP 200 | HTTP 200 | **PASS** | 2026-12-06T14:57:53Z |
| Nagios config syntax | Run `nagios4 -v` | 0 errors | Configuration valid | **PASS** | 2026-12-06T14:57:53Z |
| Service nagios4 | Verify `nagios4` is active | active | active | **PASS** | 2026-12-06T14:57:53Z |
| Service apache2 | Verify `apache2` is active | active | active | **PASS** | 2026-12-06T14:57:53Z |
| NRPE connectivity | Verify NRPE daemon responds | NRPE v4.x | NRPE v4.1.0 | **PASS** | 2026-12-06T14:57:57Z |
| NRPE `check_cpu_util` | Execute remote CPU check | Exit 0 (OK) | `OK - CPU utilization is 0% \| cpu_util=0%;80;90;0;100` | **PASS** | 2026-12-06T14:57:59Z |
| NRPE `check_mem_util` | Execute remote Memory check | Exit 0 (OK) | `OK - Memory utilization is 37% (338MB/909MB)` | **PASS** | 2026-12-06T14:57:59Z |
| NRPE `check_disk_root` | Execute remote Disk check | Exit 0 (OK) | `DISK OK - free space: / 16354MiB (87% inode=96%)` | **PASS** | 2026-12-06T14:57:59Z |
| NRPE `check_nginx_service` | Execute remote Nginx process check | Exit 0 (OK) | `OK - Nginx is active and running (3 processes)` | **PASS** | 2026-12-06T14:57:59Z |
| NRPE `check_puppet_freshness` | Execute remote Puppet freshness check | Exit 0 (OK) | `OK - Puppet last ran 212s ago (exit_code=0)` | **PASS** | 2026-12-06T14:57:59Z |
| NRPE `check_uptime` | Execute remote Uptime check | Exit 0 (OK) | `OK - System up 9 hours, 32 minutes` | **PASS** | 2026-12-06T14:57:59Z |
| Puppet manifest syntax | Validate `site.pp` on Managed Server | Exit 0 | Valid | **PASS** | 2026-12-06T14:58:05Z |
| Puppet periodic timer | Verify `puppet-enforce.timer` is active | active | active | **PASS** | 2026-12-06T14:58:06Z |
| Puppet drift restoration | Inject `# DRIFT TEST` & verify Puppet reverts it | Drift reverted | Restored cleanly | **PASS** | 2026-12-06T14:58:09Z |
| Self-healing E2E | Stop Nginx; Nagios detects HARD CRITICAL & Puppet restores HTTP 200 | HTTP 200 restored | Restored in 76s | **PASS** | 2026-12-06T14:59:29Z |

## Summary
- **Total Passed:** 24 / 24
- **Total Failed:** 0
- **Measured End-to-End Self-Healing Recovery Time (Outage -> HTTP 200):** 76 seconds
