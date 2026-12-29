#!/bin/bash
# PVE-specific checks, run over SSH after the common boot bar passes.
set -e

uname -r | grep -q pve
pveversion
ip -o link show enp0s2
modprobe zfs
zpool --version
systemctl is-active --quiet pveproxy pvedaemon pve-cluster pvestatd
curl -ks -o /dev/null -w "%{http_code}\n" https://localhost:8006/ | grep -q 200
