# Proposal

## Why

The proxmox-ve image boots a hypervisor with a hardcoded identity (`pve`
hostname, static `/etc/hosts`, static `vmbr0` config baked into the image) and
no first-boot provisioning path. Deploying it anywhere means either accepting
that identity or mutating the disk/image by hand. cloud-init with a NoCloud
seed gives the image the same first-boot story every other cloud image has:
hostname, users, and SSH keys injected at install/boot time without rebuilding
the image.

## What Changes

- Install `cloud-init` from the Debian trixie archive in the proxmox-ve image
  and enable `cloud-init.target` (which pulls in the init/local/main/final
  chain), matching how the guest image does it.
- Restrict the datasource list to **NoCloud** (+ `None` fallback) so a host
  with no seed attached boots exactly as before and never probes network
  metadata services.
- Configure cloud-init to render network configuration with the **ENI
  (ifupdown) renderer**, so a seed that carries `network-config` writes
  ifupdown-compatible stanzas into `/etc/network/interfaces.d/` (sourced by
  the shipped `/etc/network/interfaces`) instead of fighting the
  ifupdown2/`vmbr0` setup. Network rendering happens only when a seed
  provides network config; the shipped static `vmbr0` default is unchanged.
- Document in the README: NoCloud-only datasource, how to attach a seed
  (CIDATA ISO / `ds=nocloud` kernel args), what the default (no seed) boot
  looks like, and that the static `vmbr0` default remains for seedless
  installs.
- No baked-in identity, no auth keys, no auto-enrollment of anything; a seed
  is operator-supplied at deploy time.

Not in scope: changing the default `/etc/network/interfaces`, PVE cluster
setup, Tailscale enrollment, or any image beyond `containers/proxmox-ve`.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `proxmox-ve-image`: adds a requirement that the image ships cloud-init
  configured for NoCloud-only first-boot provisioning, with ENI network
  rendering, inert when no seed is attached.

Note: `proxmox-ve-image` already has two unarchived deltas in flight
(`proxmox-ve-tailscale`, `arm64-images`); this change adds a new requirement
to the same capability. The deltas merge at archive time.

## Impact

- `containers/proxmox-ve/Containerfile`: install `cloud-init`; enable
  `cloud-init.target`; add a `/etc/cloud/cloud.cfg.d/` drop-in limiting the
  datasource list to NoCloud and selecting the ENI renderer.
- `containers/proxmox-ve/README.md`: feature-summary bullet, deploy-time
  seed instructions, and an accepted-risks/verification note.
- Runtime: `cloud-init` runs its init/local/main/final stages on first
  boot; with no seed attached it self-disables after the local stage and the
  boot path is otherwise unchanged. With a seed, hostname/users/SSH
  keys/(optionally) network config are applied before multi-user.
- No change to the bootloader, kernel, composefs layout, PVE packages, or
  the default vmbr0 configuration.
