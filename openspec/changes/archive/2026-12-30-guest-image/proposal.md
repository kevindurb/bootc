# Proposal

## Why

The homelab is migrating from k8s to Proxmox VE, and the migration plan is
moving its guests from Debian LXCs to bootable OCI (bootc) VMs so that every
machine in the estate — hypervisors and guests alike — is built, signed,
and updated as an image from this repository. No guest image exists today,
and the homelab's CI (see the homelab change `ci-tested-playbooks`) needs an
artifact it can boot in QEMU and converge with Ansible before any hardware
exists. The image must exist first.

## What Changes

- New image definition at `containers/guest/` producing a headless,
  bootc-based Fedora guest VM image, published as `ghcr.io/kevindurb/guest`.
- Base: `quay.io/fedora/fedora-bootc` (same family as this repo's Fedora
  images), keeping glibc/SELinux/quadlet behavior aligned with Fedora CoreOS
  hosts elsewhere in the estate (drone-04).
- Contents (deliberately thin — the image is the OS, Ansible owns config):
  `tailscale`, `podman`, `cloud-init`, `openssh-server`, `qemu-guest-agent`,
  `chrony`. No applications, no users beyond what Fedora ships.
- `cloud-init` is included so each VM clone gets its identity (hostname,
  network, SSH key) from a per-instance seed (PVE cloud-init drive or an
  equivalent NoCloud seed in CI), instead of per-guest image builds.
- Image is wired into `.github/workflows/build.yml` like every other image
  (path filter, build, cosign sign), published with the standard tag set
  (`latest`, dated, `sha`).
- Homelab CI consumes `ghcr.io/kevindurb/guest:latest` directly; no copy of
  the image or its build inputs lives in the homelab repo.
- Not in scope: per-guest application images (quadlet-pulled at converge
  time on the guest), cloud-init data source generation (that lives in the
  consumer), any Proxmox-side automation, ARM builds.

## Capabilities

### New Capabilities
- `guest-image`: The bootable Fedora-based standard homelab guest image —
  what it contains, how it is built and published, and its boot/SSH/cloud-init
  contract with Ansible and with PVE.

### Modified Capabilities

(none)

## Impact

- New `containers/guest/` directory (Containerfile, README with
  accepted-risk list); new entries in `.github/workflows/build.yml`
  (`changes` filter + build job); README image table gains a row.
- New published artifact `ghcr.io/kevindurb/guest` consumed by the homelab
  repo's CI and, later, by Proxmox VE as the VM base for every service guest.
- Dependency: `quay.io/fedora/fedora-bootc` base (floating on the Fedora
  release tag, refreshed by weekly rebuilds like the other images in this
  repo).
- Downstream effect on the homelab repo: guests are bootc VMs, not Debian
  LXCs — MIGRATION.md and the stage-2 change in `kevindurb/homelab` are
  updated there (tracked in that repo's change, not here).
