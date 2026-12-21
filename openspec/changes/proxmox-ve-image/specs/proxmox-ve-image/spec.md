# Spec Delta

## Purpose

Defines the behavior of the Proxmox VE bootc image this repository builds: an immutable, OCI-image-distributed Debian-based hypervisor that boots into a working Proxmox VE 9 system with ZFS available for guest storage, updatable and rollback-capable through the bootc mechanism.

## ADDED Requirements

### Requirement: Image builds from this repository
The image SHALL be buildable from a Containerfile in this repository using the documented build steps, FROM the published `ghcr.io/bootcrew/debian-bootc` base, and SHALL pass `bootc container lint`.

#### Scenario: Clean build succeeds
- **WHEN** a builder runs the documented build command on a clean checkout
- **THEN** the image builds without network or pinning surprises and `bootc container lint` exits successfully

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
The image SHALL use ifupdown2 with `/etc/network/interfaces` and provide a `vmbr0` Linux bridge suitable for guest networking, replacing the base image's netplan/systemd-networkd stack.

#### Scenario: Bridge present after boot
- **WHEN** the booted system reaches multi-user target
- **THEN** `vmbr0` exists and is manageable through PVE's network tooling

### Requirement: Accepted-risk posture is documented
The image SHALL document its known limitations: Debian unstable base with trixie-pinned PVE packages, no Secure Boot, rollback limited to node-local state (never cluster/pmxcfs state), and a non-production support status.

#### Scenario: Operator reads the image docs
- **WHEN** an operator reads the image documentation in this repository
- **THEN** the accepted risks and their consequences are stated explicitly
