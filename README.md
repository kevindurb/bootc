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
| `workstation` | Kinoite | KDE desktop environment |
| `htpc` | Kinoite | Plasma Bigscreen TV shell with NVIDIA 580 LTS (Pascal) |
| `tablet` | Kinoite | Touch device with fingerprint/camera |
| `steamdeck` | Bazzite | Gaming-optimized |
| `router` | uCore | DHCP/DNS server with dnsmasq |
| `k8s-node` | uCore | Kubernetes node with k3s |
| `wg-hub` | uCore | WireGuard VPN gateway |
| `apx` | Golang | Vanilla OS package manager |

## SSH post-quantum key exchange

The Kinoite-based images (including `workstation`, `htpc`, `tablet`,
`macbook`, and `family-macbook`), `steamdeck`, and `ci-runner` enforce
post-quantum-only SSH key exchange for both the server and the client via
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
