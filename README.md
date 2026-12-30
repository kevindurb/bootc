# bootc

Bootable container images for immutable Fedora-based systems.

## Quick Start

```bash
# List available tasks
task --list-all

# Build a container image
task containers:workstation

# Create bootable disk image
podman run --rm -it --privileged \
  --security-opt label=type:unconfined_t \
  -v $(pwd)/output:/output \
  -v /var/lib/containers/storage:/var/lib/containers/storage \
  quay.io/centos-bootc/bootc-image-builder:latest \
  --target-arch $(uname -m) \
  --type raw \
  --local ghcr.io/kevindurb/workstation

# Test with QEMU
task qemu:qemu-x86_64
```

## Available Images

| Image | Base | Purpose |
|-------|------|---------|
| `guest` | fedora-bootc | Headless homelab service guest (cloud-init, tailscale, podman) |
| `workstation` | Kinoite | KDE desktop environment |
| `htpc` | Kinoite | Plasma Bigscreen TV shell with NVIDIA 580 LTS (Pascal) |
| `ha-assist` | fedora-bootc (arm64) | Headless Raspberry Pi voice satellite for Home Assistant ([details](containers/ha-assist/README.md)) |
| `tablet` | Kinoite | Touch device with fingerprint/camera |
| `m1-macbook` | Asahi Kinoite | Apple Silicon dev laptop (bare metal via Asahi) |
| `steamdeck` | Bazzite | Gaming-optimized |
| `router` | uCore | DHCP/DNS server with dnsmasq |
| `k8s-node` | uCore | Kubernetes node with k3s |
| `wg-hub` | uCore | WireGuard VPN gateway |
| `apx` | Golang | Vanilla OS package manager |

All Kinoite-based images (`kinoite`, `workstation`, `tablet`, `macbook`,
`family-macbook`, `htpc`) are built directly on Fedora's
`quay.io/fedora/fedora-kinoite` base — no third-party image bases. Out-of-tree
kernel modules (Broadcom `wl`, NVIDIA 580) are compiled at image build time
against the image's kernel. Existing deployments rebase in place on the next
image pull since the image references are unchanged; `sudo bootc rollback`
reverts to the previous deployment if anything goes wrong.

`guest`, `debian-trixie`, and `proxmox-ve` are published as multi-arch
(`linux/amd64` + `linux/arm64`) manifest lists — pulls resolve the right
arch automatically. All other images are `linux/amd64` only.

## SSH post-quantum key exchange

The Kinoite-based images (including `workstation`, `htpc`, `tablet`,
`macbook`, `family-macbook`, and `m1-macbook`) and `steamdeck`
enforce post-quantum-only SSH key exchange for both the server and the client via
`/etc/ssh/sshd_config.d/30-pq-kex.conf` and
`/etc/ssh/ssh_config.d/30-pq-kex.conf`:

```
KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512
```

`mlkem768x25519-sha256` is the preferred ML-KEM hybrid available in OpenSSH
9.9/10 and newer. `sntrup761x25519-sha512` is kept so OpenSSH 9.0–9.8 peers can
still interoperate. Classical key exchange (curve25519, ECDH, DH) is never
negotiated.

This is intentionally breaking: both ends must support one of these
algorithms. OpenSSH 9.0 or newer is required for the SNTRUP fallback, and
9.9/10 or newer for ML-KEM; pre-9.0 peers cannot connect.

For legacy hosts that only offer classical key exchange, override the
algorithm per connection:

```bash
ssh -oKexAlgorithms=curve25519-sha256 user@legacy-host
```

or persistently in `~/.ssh/config`:

```
Host legacy-host
    KexAlgorithms curve25519-sha256,curve25519-sha256@libssh.org
```

Command-line options and user configuration take precedence over the
system-wide drop-in, so the override applies only to the host you name.

## Installing on an Apple Silicon Mac

`m1-macbook` is built for `linux/arm64` on top of the
[Fedora Asahi Remix Atomic Desktops](https://github.com/fedora-asahi-remix-atomic-desktops/images)
Kinoite image (the Asahi boot chain and GPU drivers are required on Apple
Silicon). There is no bootc installer ISO for Apple Silicon, so installation
is a rebase onto an existing Asahi install:

1. Install Fedora Asahi Remix (the Kinoite variant) on the Mac with the
   [Asahi installer](https://asahilinux.org/fedora/).
2. Boot into it, then switch to this image:

   ```bash
   sudo bootc switch quay.io/kevindurb/m1-macbook:latest
   sudo systemctl reboot
   ```

   Or equivalently: `sudo rpm-ostree rebase ostree-image-signed:registry:quay.io/kevindurb/m1-macbook:latest`

3. If the new deployment fails to boot, select the previous deployment from
   the boot menu, or run `sudo bootc rollback` once booted.

The image tracks the Asahi project's Fedora release support (currently F44),
so it may trail the x86_64 images. Like the other images it is signed with
the repo's cosign key (`cosign.pub`).

## Pull Pre-built Images

```bash
podman pull ghcr.io/kevindurb/<image>:latest
```

Images are automatically built weekly and signed with cosign.

## Requirements

- [Podman](https://podman.io/)
- [Task](https://taskfile.dev/)
- QEMU (for local testing)

## Project Structure

```
containers/     # Container image definitions
scripts/        # Installation scripts
.taskfiles/     # Task definitions for building/testing
```

## License

MIT
