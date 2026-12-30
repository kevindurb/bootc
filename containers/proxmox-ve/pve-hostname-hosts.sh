#!/bin/sh
# PVE requires the node hostname to resolve to a non-loopback address or
# pmxcfs refuses to start, which wedges multi-user.target and every
# subsequent boot stage. On DHCP networks the address only exists once the
# NIC is up, so a seed can't carry it. Append/replace a marker line mapping
# the hostname to the primary global IPv4. Runs on every boot; idempotent.
set -eu

host=$(hostname)
ip=$(ip -4 -o addr show scope global up | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -n1)
[ -n "$ip" ] || exit 0
if awk -v h="$host" '$1 !~ /^(127\.|::1$)/ && $0 ~ "(^|[[:space:]])" h "([[:space:]]|$)" { found=1 } END { exit !found }' /etc/hosts; then
	exit 0
fi
# Drop any stale managed line, then add the current mapping.
sed -i '\# # pve-hostname-hosts$#d' /etc/hosts
printf '%s %s # pve-hostname-hosts\n' "$ip" "$host" >> /etc/hosts
