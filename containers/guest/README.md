# guest

Headless Fedora-bootc image for homelab service guests — the VMs that run
the podman-quadlet services (svc-core, svc-monitoring, media, svc-arr,
immich, svc-apps, omada) on the Proxmox VE cluster. One image for every
guest; per-guest identity comes from a cloud-init NoCloud seed at first
boot, never from the image.

Consumed by:

- **PVE**: clones are made per guest; `cicustom`/cloud-init drive supplies
  hostname, network, and the admin SSH key.
- **Homelab CI** (`kevindurb/homelab`, `.github/workflows/test.yml`):
  pulls `:latest`, boots it in QEMU with a seed, converges the playbooks
  for the guest class under test, and gates merges on success.

## Contents

| Package | Why |
| --- | --- |
| `tailscale` | tailnet membership; not enrolled at build time |
| `podman` | runs every service as a quadlet |
| `cloud-init` | per-clone identity (hostname, network, SSH key) |
| `openssh-server` | Ansible transport |
| `qemu-guest-agent` | clean PVE shutdown, fs-freeze for vzdump |
| `chrony` | time sync |
| `shadow-utils`, `passt`, `fuse-overlayfs`, `netavark`, `aardvark-dns` | rootless podman toolchain (userns helpers, pasta networking, overlay fallback, port mapping, container-name DNS) |

## Rootless workloads (`core` user)

Every quadlet in this image's consumers (homelab) runs as an unprivileged
user, not root. The image provides:

- **`core`** — uid/gid 1000 (mirrors Fedora CoreOS and the homelab NFS
  export's ownership), locked password, bash shell, home `/home/core`
  (lives on the persistent `/var`).
- **Linger** — `/var/lib/systemd/linger/core` is baked in, so the `core`
  user manager starts at boot and user quadlets (`~core/.config/containers/systemd/*.container`,
  `WantedBy=default.target`) start without any login.
- **subuid/subgid** — `core:100000:65536` in both files.
- **Nothing else** — no SSH keys, no Tailscale identity, no lingering
  system objects beyond the marker file.

Verification: boot the image and run
`runuser -u core -- env XDG_RUNTIME_DIR=/run/user/1000 podman info`;
expect `host.security.rootless: true`. A quadlet in
`~core/.config/containers/systemd/` with `[Install] WantedBy=default.target`
shows up under `default.target.wants` after `systemctl --user daemon-reload`.

Nothing else beyond the `core` workload user described below. No
applications, no keys, no tailscale state. If a
playbook seems to need a package this image doesn't have, the fix is an
image change here — not `dnf` at converge time (the root filesystem is
read-only composefs; package mutation at runtime is unsupported).

## Build

```console
$ podman build -t localhost/guest containers/guest
```

CI builds and pushes `ghcr.io/kevindurb/guest:{latest,YYYY.MM.DD,<sha>}`
on pushes touching `containers/guest/` or weekly (see
`.github/workflows/build.yml`); images are cosign-signed. The shared tags
are multi-arch manifest lists covering `linux/amd64` and `linux/arm64`
(built on native runners; per-arch intermediates are tagged `<tag>-amd64` /
`<tag>-arm64`), so `podman pull ghcr.io/kevindurb/guest` does the right
thing on either architecture.

## Accepted risks

- Base is the floating `fedora-bootc:44` tag, refreshed weekly — same
  posture as the other Fedora images in this repo; a bad upstream rebuild
  is surfaced by the homelab CI boot-and-converge gate and by the weekly
  scheduled rebuild.
- No Secure Boot support work (unsigned kernel, like the rest of the
  estate). Secure Boot stays off.
- No unattended `bootc upgrade`; upgrades are deliberate, image-rebuild
  driven, one guest at a time, with `bootc rollback` as the escape hatch.
- bootc composefs means no in-place package installs ever; drift is
  impossible by construction, at the cost of requiring an image rebuild
  for any new runtime dependency.

## Verify

Automated: the homelab repo's CI (`.github/workflows/test.yml` in
`kevindurb/homelab`) boots this image in QEMU, seeds it with cloud-init,
and converges the real guest playbooks against it on every relevant PR —
that is the standing verification for this image.

Manual smoke test: use `.github/workflows/reusable-boottest.yml` (or read
`boottest.yml` for how the `guest` leg runs) — same disk-install + QEMU
recipe. For a cloud-init smoke test, boot with a NoCloud seed (cloud-init
user-data with an SSH key), then check `systemctl is-system-running`, SSH
in, and confirm `tailscale status`
reports `Logged out`. The result is recorded in the `guest-image` OpenSpec
change.
