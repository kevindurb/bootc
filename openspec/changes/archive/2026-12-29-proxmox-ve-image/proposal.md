# Proposal

## Why

The user wants a Proxmox VE hypervisor that follows the same operating model as
this repo's Fedora bootc images: built as an OCI image, deployed atomically,
rollback-capable, with no in-place package drift. No Fedora-family PVE image
exists (PVE is Debian-only), so this introduces a Debian-based image to the
repo. There is also no maintained upstream for this (DaemonCores'
`proxmox-ve-bootc` is Developer Alpha with broken installer ISOs and a red CI;
bootcrew ships a Debian bootc base but not a PVE image), so building it here
from `ghcr.io/bootcrew/debian-bootc` doubles as a learning exercise in bootc
internals. The target is a **lab/evaluation** deployment, not production.

## What Changes

- New image definition at `containers/proxmox-ve/` producing a bootable,
  composefs/ostree-based Proxmox VE 9 image (`FROM ghcr.io/bootcrew/debian-bootc`,
  Debian unstable base, PVE packages from the `pve-no-subscription` trixie repo).
- Image contains the Proxmox VE kernel (ZFS built in) booted via the bootc
  composefs path; the Debian generic kernel is removed so exactly one
  `/usr/lib/modules/<kver>` tree exists.
- Proxmox boot-management hooks that fight the bootc model
  (`proxmox-kernel-helper` / `proxmox-boot-tool`) are neutralized.
- initramfs is rebuilt with dracut's `bootc` module for the Proxmox kernel.
- `ifupdown2` + `/etc/network/interfaces` with a `vmbr0` bridge replaces the
  base image's netplan/systemd-networkd (PVE's network tooling requires it).
- Root filesystem stays on composefs; ZFS is intended for guest disks only
  (PVE `zfspool` storage), not for the hypervisor root.
- A QEMU/KVM boot check is part of the definition of done: the image must
  reach a working Proxmox VE web UI (`:8006`) in a VM.
- Not in scope: clustering, ZFS pool creation, guest creation, HA, QDevice,
  production hardening, installer/ISO artifacts, CI for this image.

## Capabilities

### New Capabilities
- `proxmox-ve-image`: The bootable Proxmox VE image -- build, boot, and
  runtime-shape requirements for a bootc-native PVE 9 hypervisor image this
  repo builds and can be deployed to a host.

### Modified Capabilities

(none)

## Impact

- New `containers/proxmox-ve/` directory (Containerfile, overlay files,
  build documentation); no changes to existing Fedora images.
- New OpenSpec change `proxmox-ve-image`.
- Build-time dependencies on external infrastructure:
  `ghcr.io/bootcrew/debian-bootc` (upstream base), `download.proxmox.com`
  (PVE apt repos), both pinned/documented as such.
- Runtime behavior: whole-image replacement updates via `bootc upgrade` /
  reboot; config under `/etc` is 3-way merged, state under `/var` persists.
- Known-accepted risks (documented in design): Debian unstable base with
  trixie-pinned PVE packages; no Secure Boot on the Proxmox kernel; rollback
  is node-local and does not roll back cluster (pmxcfs) state.
