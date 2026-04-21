# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Purpose

IaaS infrastructure provisioning and management for the KWS (KWS Worker Service) platform — a KVM/libvirt-based virtualization stack. Ansible automates host setup, observability agent deployment, and libvirt hook wiring.

## Running Playbooks

All commands run from `ansible/` directory:

```bash
cd ansible/

# Full core node provisioning (pre_install_core role)
ansible-playbook -i inventory/doddle/hosts.yaml playbook/core/main.yaml

# Test environment
ansible-playbook -i inventory/test/hosts.yaml playbook/core/main.yaml

# Dry run
ansible-playbook -i inventory/doddle/hosts.yaml playbook/core/main.yaml --check

# Single task by tag (if tags are added)
ansible-playbook -i inventory/doddle/hosts.yaml playbook/core/main.yaml --tags "node_exporter"

# Limit to specific host
ansible-playbook -i inventory/doddle/hosts.yaml playbook/core/main.yaml --limit core1
```

`ansible.cfg` sets `roles_path = roles` and `become_method = sudo` with `become_ask_pass = True` — sudo password is prompted at runtime.

## Architecture

### Inventory Layout

- `inventory/doddle/` — production (Tailscale IPs `100.x.x.x` + internal `10.5.15.x`)
- `inventory/test/` — local VMs (`192.168.122.x`), credentials in `group_vars/all.yaml`

Node groups: `cores` (KVM hypervisor nodes), `control` (control plane at `10.5.15.3`), `ovn_con` (OVN controller).

### Role: `pre_install_core`

The main provisioning role. Executed via `playbook/core/main.yaml`. Does in order:

1. **APT packages** — qemu/libvirt stack, apparmor, curl, unzip
2. **Directory layout** — `/var/lib/kws/baseimg/`, `/var/lib/kws/userconf/`
3. **Base images** — downloads Debian 12 and Ubuntu 24.04 cloud images to `/var/lib/kws/baseimg/`
4. **Go 1.22.6** — installs to `/usr/local/go`, symlinks to `/usr/bin/go`
5. **node_exporter v1.9.1** — extracts to `/opt/node_exporter/`, creates systemd service
6. **promtail (latest)** — installs to `/usr/local/bin/promtail`, config templated to `/etc/promtail/config.yaml`, systemd service
7. **libvirt qemu hook** — `/etc/libvirt/hooks/qemu` posts VM lifecycle events (start/stop) as JSON to `status_update_target`
8. **AppArmor** — patches `/etc/apparmor.d/usr.sbin.libvirtd` for OVS and reloads

### Role: `core`

Minimal role (`roles/core/`) — only installs the APT virtualization packages. Currently not wired to any playbook (main.yaml at root uses `core`, playbook/core/main.yaml uses `pre_install_core`).

## Key Variables (`roles/pre_install_core/vars/main.yaml`)

| Variable | Value | Purpose |
|---|---|---|
| `images_list` | Debian 12, Ubuntu 24.04 URLs | Base cloud images |
| `qemu_status_target` | `/etc/libvirt/hooks/qemu` | Hook script destination |
| `status_update_target` | `http://10.5.15.3:8082/vm/redis` | VM lifecycle event POST endpoint |
| `promtail_destination` | `http://10.5.15.3:3100/loki/api/v1/push` | Loki push URL |
| `promtail_http_listen_port` | `9080` | Promtail HTTP port |

Override vars per-inventory in `group_vars/` or pass `-e` flags.

## Observability Stack

- **node_exporter** → scrapes host metrics (CPU, memory, disk, network) → Prometheus at control node
- **promtail** → ships `/var/log/kws/*` and system logs (`syslog`, `auth.log`, etc.) → Loki at `10.5.15.3:3100`
- **libvirt qemu hook** → POSTs VM state changes to `10.5.15.3:8082/vm/redis`

Promtail config template: `roles/pre_install_core/templates/promtail_conf.j2`

## Known Issues / Notes

- `init.sh` has a typo: `pip install andible` (should be `ansible`) — not used in normal flow
- `inventory/test/hosts.yaml` uses `{{ ansible_user }}` / `{{ ssh_port }}` as literal templates; actual values come from `group_vars/all.yaml` (`ansible_user: kwon`, `ssh_port: 22`)
- The root `ansible.cfg` and `ansible/ansible.cfg` are duplicates — the one inside `ansible/` is the active one when running from that directory
- AppArmor task at the end of `pre_install_core` runs a duplicate `shell` task after the `lineinfile` — may cause duplicate entries in the file
