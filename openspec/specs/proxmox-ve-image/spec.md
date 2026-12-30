# proxmox-ve-image Specification

## Purpose
TBD - created by archiving change proxmox-ve-image. Update Purpose after archive.
## Requirements
### Requirement: Image builds from this repository
The image SHALL be buildable from a Containerfile in this repository using the documented build steps, for both `linux/amd64` and `linux/arm64`, FROM the `ghcr.io/kevindurb/debian-trixie` base built from this same repository (not the bootcrew debian-bootc image), and SHALL pass `bootc container lint`. The arm64 build SHALL consume the same `pve-no-subscription` trixie repository as the amd64 build (the repository publishes an `arm64` component set) and SHALL install the arm64 Proxmox kernel (`proxmox-kernel-*-pve`, currently one revision behind amd64).

#### Scenario: Clean build succeeds
- **WHEN** a builder runs the documented build command on a clean checkout
- **THEN** the image builds without network or pinning surprises and `bootc container lint` exits successfully

#### Scenario: arm64 clean build succeeds natively
- **WHEN** a builder runs the documented build command for `linux/arm64` on an arm64 host
- **THEN** the image builds against the arm64 `pve-no-subscription` package index, installs the arm64 `proxmox-kernel-*-pve`, and `bootc container lint` exits successfully

### Requirement: Boots to a usable Proxmox VE system
A host booted from the image SHALL reach a running Proxmox VE 9 system with the web interface reachable and the Proxmox kernel actually in use.

#### Scenario: Fresh boot from installed disk
- **WHEN** the image is installed to a disk (e.g. via `bootc install` into a VM raw disk) and booted
- **THEN** the system boots to multi-user/graphical-equivalent target without manual intervention
- **AND** `pveversion` reports Proxmox VE 9.x running on the Proxmox kernel
- **AND** the web UI answers HTTPS on port 8006

#### Scenario: Boot in QEMU for validation
- **WHEN** the image is built and booted under qemu/kvm as part of repository validation
- **THEN** the same guest reaches the Proxmox web UI within a normal boot timeout

### Requirement: Single kernel, ZFS-ready
The image SHALL ship exactly one kernel — the Proxmox kernel — and the ZFS kernel module SHALL be available for guest storage pools.

#### Scenario: ZFS module loads
- **WHEN** the booted system probes the kernel for ZFS
- **THEN** `zpool` reports ZFS present and `modprobe zfs` succeeds

#### Scenario: Single module tree
- **WHEN** the image is inspected
- **THEN** `/usr/lib/modules` contains exactly one kernel version directory, matching the running kernel

### Requirement: Atomic update and rollback
The system SHALL be updatable and recoverable using bootc semantics, with no in-place package mutation required.

#### Scenario: Update and roll back
- **WHEN** the image reference is updated (`bootc upgrade`) and the host reboots
- **THEN** the new deployment boots as the default
- **AND** `bootc rollback` plus reboot returns the host to the previous deployment

### Requirement: Immutable root, persistent state
The hypervisor root filesystem SHALL be read-only composed (composefs/ostree via bootc), with machine state under `/var` (including `/var/lib/pve-cluster`) persisting across reboots, upgrades, and rollbacks.

#### Scenario: State survives reboot
- **WHEN** a VM disk is provisioned on a ZFS pool and the host reboots into an updated or rolled-back deployment
- **THEN** the VM definition and its ZFS zpool remain intact and startable

### Requirement: PVE-native networking
The image SHALL use ifupdown2 with `/etc/network/interfaces`, replacing the base image's netplan/systemd-networkd stack. The image SHALL NOT ship any external-interface or bridge configuration: `/etc/network/interfaces` carries loopback only plus a `source` line for `/etc/network/interfaces.d/`. Node network configuration (including `vmbr0`) SHALL be supplied at provisioning time — typically via a NoCloud seed rendered by cloud-init, or by the operator — and SHALL be defined exactly once.

#### Scenario: Seed-provided bridge
- **WHEN** the host is provisioned with a NoCloud seed whose `network-config` defines `vmbr0`
- **THEN** cloud-init renders the stanzas into `/etc/network/interfaces.d/`, ifupdown2 applies them on boot, and `vmbr0` is manageable through PVE's network tooling

#### Scenario: Fresh boot with no bridge in the image
- **WHEN** the image is installed and booted without network provisioning
- **THEN** `/etc/network/interfaces` defines only loopback and the `interfaces.d` source line, no bridge exists, and no external interface is configured by the image

### Requirement: Accepted-risk posture is documented
The image SHALL document its known limitations: a single-release Debian trixie base (no sid/trixie skew; PVE's trixie packages are the same release as the base), no Secure Boot, rollback limited to node-local state (never cluster/pmxcfs state), and a non-production support status.

#### Scenario: Operator reads the image docs
- **WHEN** an operator reads the image documentation in this repository
- **THEN** the accepted risks and their consequences are stated explicitly, and no stale sid/trixie skew risk remains documented


### Requirement: Tailscale client from the official repository
The image SHALL install the Tailscale client from Tailscale's official apt repository (`pkgs.tailscale.com`, `sid` suite), with the repository key verified at build time, and SHALL enable `tailscaled.service` so it starts on boot. The image SHALL NOT bake in a tailnet auth key or join a tailnet automatically; enrollment is performed by the operator at deploy time.

#### Scenario: Tailscale installed from official repo
- **WHEN** the image is built
- **THEN** `tailscale` and `tailscaled` come from `pkgs.tailscale.com` (not the Debian archive), verified against the pinned repository key
- **AND** `apt-cache policy tailscale` shows the Tailscale repository as the candidate source

#### Scenario: Daemon enabled but not enrolled
- **WHEN** the booted system reaches multi-user target
- **THEN** `tailscaled.service` is active
- **AND** the node is not a member of any tailnet until the operator runs `tailscale up`

### Requirement: Cloud-init first-boot provisioning
The image SHALL ship cloud-init configured to run at first boot with the NoCloud datasource only, so an operator-supplied seed (CIDATA ISO, kernel arguments, or `/var/lib/cloud/seed/nocloud`) can set the host's hostname, users, SSH authorized keys, network configuration, and `/etc/hosts` entries. The image SHALL NOT ship any bridge or external network configuration: `/etc/network/interfaces` carries only loopback and a `source` line for `interfaces.d/`. Provisioning with a seed is REQUIRED: booting without one is unsupported and yields no network configuration (cloud-init applies none, and the stock DHCP fallback cannot complete inside this image). No instance-specific identity (hostname-specific hosts entries, keys, passwords) SHALL be baked into the image.

#### Scenario: Seed with identity is applied on first boot
- **WHEN** the image is installed to disk and booted with a NoCloud seed providing a hostname, a user with an SSH authorized key, and an `/etc/hosts` entry mapping that hostname to the node's address
- **THEN** the system comes up with that hostname, the user can authenticate with the seeded key, and `getent hosts $(hostname)` resolves to the seeded address, without any image rebuild

#### Scenario: No seed attached
- **WHEN** the image is booted without a seed
- **THEN** cloud-init finds no datasource and applies no network configuration; the boot is not guaranteed to complete (the stock DHCP fallback cannot lease under this image's AppArmor policy), and the configuration is unsupported; the operator must attach a seed or provide network configuration out of band

#### Scenario: Seed provides network configuration
- **WHEN** the NoCloud seed carries `network-config`
- **THEN** cloud-init renders it with the ENI (ifupdown) renderer into `/etc/network/interfaces.d/50-cloud-init` (no extension), and ifupdown2 applies it on boot; `vmbr0` is defined exactly once (by the seed), and the rendered file is the only bridge definition on the system

#### Scenario: Seed provides identity but no network configuration
- **WHEN** the NoCloud seed carries `network-config` with `config: disabled`
- **THEN** cloud-init applies no network configuration, no DHCP fallback is attempted, `/etc/network/interfaces.d/` stays empty (or untouched), and networking is whatever the operator configured out of band

#### Scenario: Seed absent but system previously provisioned
- **WHEN** a host previously provisioned from a seed boots again with the seed detached
- **THEN** the identity applied on first boot persists (state lives under `/var/lib/cloud`) and cloud-init does not re-apply identity; the boot is still in the unsupported no-seed state described above (no network configuration; the DHCP fallback may stall networking), so keeping the seed attached — or removing the stale `interfaces.d/50-cloud-init` stanza — is the operator's responsibility
