# Testing and Acceptance Checklist

All automated tests are implemented in `automated-web-server-monitoring/tests/` and recorded in [`automated-web-server-monitoring/evidence/test-results.md`](../automated-web-server-monitoring/evidence/test-results.md).

## Automated Test Suites
- `tests/test-security.sh` — Checks no hard-coded Nagios password, `host_key_checking = True`, `dont_blame_nrpe=0`, Git secret hygiene, and safe cleanup state preservation.
- `tests/test-deployment.sh` — Runs `terraform fmt -check`, `terraform validate`, `ansible-playbook --syntax-check`, and verifies HTTP 200 on `/` and `/status.json`.
- `tests/test-monitoring.sh` — Runs `nagios4 -v /etc/nagios4/nagios.cfg` and verifies `nagios4` and `apache2` services are active.
- `tests/test-nrpe.sh` — Verifies `check_nrpe` handshake and all 6 remote checks (`check_cpu_util`, `check_mem_util`, `check_disk_root`, `check_nginx_service`, `check_puppet_freshness`, `check_uptime`).
- `tests/test-puppet.sh` — Validates `site.pp` syntax, `puppet-enforce.timer`, and (with `--disruptive`) tests configuration drift injection and restoration.
- `tests/test-recovery.sh` — (With `--disruptive`) Stops Nginx, waits for Nagios `HARD CRITICAL` + Puppet self-healing, and measures restoration time until HTTP 200 returns.

## Latest Verified Run (2026-12-06T14:57:36Z)
- **Result:** 24/24 PASS, 0 FAIL
- **Puppet Drift Restoration:** PASS (reverted `# DRIFT TEST` in `/etc/nginx/sites-available/default`)
- **End-to-End Self-Healing:** PASS (Nginx restored to HTTP 200 in **76 seconds**)
