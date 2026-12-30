#!/bin/bash
# PVE-specific checks, run over SSH after the common boot bar passes.
set -e

uname -r | grep -q pve
pveversion
nic=$(ip -o link show | awk -F': ' '{print $2}' | grep -E '^(en|eth)' | grep -v '^lo$' | head -1)
test -n "$nic" || { echo "no external NIC found" >&2; exit 1; }
ip -o link show "$nic"
modprobe zfs
zpool --version
systemctl is-active --quiet pveproxy pvedaemon pve-cluster pvestatd
curl -ks -o /dev/null -w "%{http_code}\n" https://localhost:8006/ | grep -q 200
