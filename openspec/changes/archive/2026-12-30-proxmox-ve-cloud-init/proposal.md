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
- Restrict the datasource list to **NoCloud** (+ `None` fallback) and
  disable the `growpart`/`resizefs` modules (composefs can never be resized
  in place). A seed is **required** to provision the host: without one,
  cloud-init applies no network configuration and the boot does not complete
  networking (unsupported; the stock DHCP fallback cannot lease inside this
  image). With a seed, cloud-init never probes network metadata services.
- Use cloud-init's default **ENI (ifupdown) renderer** (first in its
  priority list; pinning it explicitly breaks config resolution) so a seed
  that carries `network-config` writes ifupdown-compatible stanzas into
  `/etc/network/interfaces.d/50-cloud-init` (sourced by the shipped
  `/etc/network/interfaces`) instead of fighting ifupdown2.
- **Drop the shipped static `vmbr0` block** from `/etc/network/interfaces`;
  the image ships only loopback plus the `interfaces.d` source line. The
  bridge exists only when a seed (or the operator) defines it — no duplicate
  `vmbr0` stanza to reconcile, and no baked-in LAN layout that is wrong for
  every real site.
- **Hostname resolution stays deployer-owned**: the drop-in sets
  `manage_etc_hosts: localhost` (cloud-init manages only the loopback lines),
  and seeds supply the node's `hostname → IP` line via `write_files`. PVE
  requires the hostname to resolve at every boot; verification asserts it.
- Document in the README: NoCloud-only datasource, how to attach a seed
  (CIDATA ISO / `ds=nocloud` kernel args), that a seed is required
  (seedless boots do not complete networking), and that the seed is where
  `vmbr0` gets defined.
- No baked-in identity, no auth keys, no auto-enrollment of anything; a seed
  is operator-supplied at deploy time.

Not in scope: PVE cluster setup, Tailscale enrollment, or any image beyond
`containers/proxmox-ve`.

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
  `cloud-init.target`; add a `/etc/cloud/cloud.cfg.d/99-nocloud.cfg`
  dropping `growpart`/`resizefs` and pinning `manage_etc_hosts: localhost`
  and `no_ssh_fingerprints` (the image ships no `debian` user). Remove the
  static `vmbr0` block from the shipped `/etc/network/interfaces` (keep
  loopback + the `interfaces.d` source line) and trim the baked `/etc/hosts`
  to loopback entries. The Debian-default `SSH fingerprint` module and the
  composefs-incompatible growpart/resizefs modules are disabled.
- `containers/proxmox-ve/README.md`: feature-summary bullet, the seed
  contract (hostname, users, SSH keys, `network-config` for vmbr0,
  `/etc/hosts` line via `write_files`), and an accepted-risk/verification
  note. The automated boot test boots without a seed using a static-NIC
  overlay that also disables cloud-init networking (see
  `tests/boottest/proxmox-ve/overlay*/`).
- Runtime: `cloud-init` runs its init/local/main/final stages on first
  boot. Without a seed the boot does not complete networking (unsupported).
  With a seed, hostname/users/SSH keys/(optional) network config are applied
  before multi-user.
- No change to the bootloader, kernel, composefs layout, or PVE packages.
  Note: existing deployments upgrading into this image version lose the
  shipped vmbr0 block on their next reboot (see design.md, Migration Plan).
