# Proposal

## Why

The Proxmox VE image (`containers/proxmox-ve/`) boots a hypervisor with no
network-management tooling beyond its PVE-native interface; reaching it for
remote administration or VM console access currently means exposing the PVE
web UI (or SSH) directly. Tailscale gives the host tailnet connectivity with
no port forwarding and no inbound firewall holes, which is the natural way to
reach a lab hypervisor. Tailscale publishes an official Debian apt
repository, so it can be installed and kept updated from a signed repo like
the rest of the image's packages, rather than via a one-off binary download.

## What Changes

- Add the official Tailscale apt repository (`pkgs.tailscale.com`, `sid`
  suite to match the unstable base) to the proxmox-ve image: pinned keyring
  fetched at build time (checksum-verified like the PVE keyring), a
  `.sources` entry, and the `tailscale` package installed from it.
- Enable `tailscaled.service` so the daemon starts on boot. The node does
  **not** auto-join a tailnet: no auth key is baked into the image, and no
  first-boot join unit is added. The operator runs `tailscale up` (or
  otherwise provisions a key) at deploy time.
- Document in the image README (including its top-of-file feature summary) that the image ships Tailscale: the repo addition, the manual `tailscale up` deploy step, and the provenance/risk notes.
- Not in scope: auto-join via auth key, exit-node/subnet-router
  advertisement, Tailscale SSH, ACLs, or any other image changes.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `proxmox-ve-image`: adds a requirement that the image ships the Tailscale
  client from the official Tailscale apt repository with `tailscaled`
  enabled, leaving tailnet enrollment to the operator at deploy time.

Note: `proxmox-ve-image` is defined by the in-flight (complete, unarchived)
`proxmox-ve-image` change; this change's delta adds a new requirement to the
same capability. Archive `proxmox-ve-image` first or expect the two deltas to
merge at archive time.

## Impact

- `containers/proxmox-ve/Containerfile`: new keyring fetch + apt source +
  `tailscale` package install + `systemctl enable tailscaled.service`.
- `containers/proxmox-ve/README.md`: build/verify notes, provenance row for
  the Tailscale keyring and repo, manual `tailscale up` deploy step.
- Build-time dependency on `pkgs.tailscale.com` (new external apt source;
  signed repo, key checksum recorded in the Containerfile).
- Runtime: `tailscaled` runs on boot; it is inert until the operator
  enrolls the node with `tailscale up`.
- No changes to Fedora images, networking, or the PVE stack; Tailscale does
  not manage interfaces (it uses a `tailscale0` interface alongside
  ifupdown2-managed `vmbr0`).
