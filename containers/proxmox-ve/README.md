# proxmox-ve

Bootable, composefs/ostree-based **Proxmox VE 9** hypervisor image for
**lab/evaluation use only**. Built from this repository as an OCI image and
deployed with `bootc` — whole-image atomic upgrades and rollbacks, no
in-place package mutation.

- **Base**: `ghcr.io/kevindurb/debian-trixie:latest` (Debian 13 trixie,
  built from this repository — see `containers/debian-trixie/`). One Debian
  release end to end: base, PVE packages, and dependency pins all come from
  trixie (Tailscale: its `sid` suite, which ships no trixie-specific packages).
- **PVE packages**: `pve-no-subscription` repo (trixie) from download.proxmox.com
- **Kernel**: stock `proxmox-kernel-*-pve` (ZFS in-tree); the Debian
  `linux-image-*` kernel is removed, exactly one `/usr/lib/modules/<kver>` tree
- **Root filesystem**: composefs via bootc; `/etc` is 3-way merged,
  `/var` persists (holds `/var/lib/pve-cluster`)
- **ZFS**: intended for guest disks (PVE `zfspool` storage), **not** for the
  hypervisor root
- **Tailscale**: installed from the official Tailscale apt repo (`pkgs.tailscale.com`, `sid` suite); `tailscaled` is enabled but the node is **not** enrolled — join a tailnet with an operator-run `tailscale up` (no key is baked into the image)
- **Networking**: `ifupdown2` + `/etc/network/interfaces` with a `vmbr0`
  bridge (replaces the base image's netplan/systemd-networkd)

## Build

```console
$ sudo podman build -t localhost/proxmox-ve containers/proxmox-ve
```

### arm64

The image is published for `linux/amd64` and `linux/arm64` as a multi-arch
manifest on the shared tags (`latest`, dated, `sha`); pulls on arm64 hosts
resolve automatically. The arm64 build uses the same Containerfile and the
same `pve-no-subscription` trixie repo, which ships `binary-arm64` (the arm64
kernel trails amd64 by one or two revisions; that is upstream's cadence, not
a pin). No other changes: same packages, same layout, same deploy procedure
with `qemu-system-aarch64` and AAVMF pflash in place of the x86 ovmf
firmware. Proxmox validates arm64 on NVIDIA Grace/Vera; the arm64 leg also
boot-tests under QEMU `virt` on `ubuntu-24.04-arm` (the common case for
Apple Silicon hosts running the VM under an aarch64 hypervisor). The arm64
build/boot path is newer than the amd64 one — treat first boots as
bring-up, and report results.

(To build against a locally-built base instead of the published one:
`sudo podman build --build-arg DEBIAN_TRIXIE_BASE=localhost/debian-trixie:local -t localhost/proxmox-ve .`)

(or `cd containers/proxmox-ve && sudo podman build -t localhost/proxmox-ve .`)

Notes on what the build does and why:

- The base image preserves its dpkg database (`/var/lib/dpkg`), so `apt` and
  `dpkg` work in derived builds out of the box — no snapshot reconstruction.
  Everything in the image comes from trixie (plus PVE's and Tailscale's repos);
  there is no cross-release pinning anywhere.
- The `proxmox-kernel-helper` / `proxmox-boot-tool` / `zz-proxmox-boot`
  hooks are diverted to `/bin/true` before any PVE package is installed —
  they manage legacy ESP/GRUB boot entries and would fight bootc's boot path.
- The PVE enterprise repo (`enterprise.proxmox.com`) that `proxmox-ve` pulls
  in by default is removed; this image uses `pve-no-subscription` only.
- `/var/lock → /run/lock`, `/var/mail → /var/spool/mail` and the various
  `/var` directories the packages expect are recreated so daemons
  (pvedaemon, pveproxy, dpkg, apt) work at runtime.
- A local AppArmor override for `chronyd` (`/etc/apparmor.d/local/usr.sbin.chronyd`)
  grants the disconnected-path notify/journal writes this kernel enforces;
  without it chrony exits at startup (`Could not send notification to
  $NOTIFY_SOCKET`).
- chrony is enabled and `systemd-timesyncd` masked (Debian enables timesyncd
  by default; two NTP clients are worse than one).
- The official Tailscale apt repo (`https://pkgs.tailscale.com/stable/debian`,
  `sid` suite — no trixie-specific packages exist and Tailscale's packages
  have no distro-specific dependencies) is added with its keyring pinned by
  sha256 at build time
  (`sid.noarmor.gpg`, sha256 `3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39`,
  key fingerprint `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868`,
  Tailscale Inc. package repository signing key). If the key ever rotates,
  the build fails loudly; update the checksum deliberately. Tailscale ships
  no trixie-specific packages, so no suite pin is needed.
- `tailscaled.service` is enabled but the node is **not** enrolled in any
  tailnet: no auth key is baked into the image. Join at deploy time with
  `sudo tailscale up` (add `--advertise-tags=...` etc. as appropriate for
  your tailnet). Node state persists in `/var/lib/tailscale` across reboots,
  upgrades, and rollbacks. To use, for example, an ephemeral auth key passed
  at `tailscale up` time, keep it out of the image and out of git.

Lint (run after building):

```console
$ sudo podman run --rm localhost/proxmox-ve bootc container lint
```

Expect `Checks passed` with ~3 non-fatal warnings (non-empty `/run` and
`/tmp` from package postinst, `_ssh` group without a sysusers.d entry,
`/var` content without tmpfiles.d entries) — all inherent to the Debian
packages and also present upstream.


## Deploy / boot test

`bootc install to-disk` must run **inside** the image with `--privileged`.
The image installs with the composefs backend (the stock Debian kernel image
layout is not suitable for the ostree+bootupd path; Debian has no `bootupd`):

```console
$ fallocate -l 16G proxmox-ve.raw
$ sudo podman run --rm --privileged --pid=host --net=host \
    -v /dev:/dev -v /var/lib/containers:/var/lib/containers \
    -v "$PWD":/data \
    localhost/proxmox-ve \
    bootc install to-disk --composefs-backend --via-loopback /data/proxmox-ve.raw \
      --filesystem ext4 --wipe --bootloader systemd \
      --karg console=tty0 --karg console=ttyS0,115200n8 \
      --source-imgref containers-storage:localhost/proxmox-ve:latest \
      --root-ssh-authorized-keys /data/id_ed25519.pub   # optional
```

`--via-loopback` manages the loop device itself. The image has **no default
password**; inject a key at install time (`--root-ssh-authorized-keys`) or
set one on first boot via console to log in.

Boot in QEMU (OVMF) and verify:

```console
$ qemu-img create -f qcow2 -F raw -b proxmox-ve.raw test-overlay.qcow2
$ cp /usr/share/edk2/ovmf/OVMF_VARS.fd OVMF_VARS.fd   # writable NVRAM copy
$ qemu-system-x86_64 -enable-kvm -machine q35 -cpu host -m 8192 -smp 4 \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd \
    -drive if=pflash,format=raw,file=OVMF_VARS.fd \
    -drive file=test-overlay.qcow2,format=qcow2,if=virtio \
    -netdev user,id=n0,hostfwd=tcp::8122-:22,hostfwd=tcp::8443-:8006 \
    -device virtio-net-pci,netdev=n0 -display none -serial file:console.log -daemonize
```

> For automated boot tests, a throwaway variant image is useful: identical to
> the release image except `/etc/network/interfaces` uses the QEMU NIC
> (`enp0s2`, slirp subnet `10.0.2.0/24`) and `/etc/hosts` maps `pve` to
> `10.0.2.15` — i.e. exactly what a real operator writes at deploy time.
> Nothing else differs.

The shipped default has `vmbr0` with **no bridge ports** (it comes up on any
hardware but carries no traffic until you enslave a NIC). At deploy time,
set the real NIC and addresses in `/etc/network/interfaces`:

```
auto vmbr0
iface vmbr0 inet static
    address 192.168.100.2/24
    gateway 192.168.100.1
    bridge-ports eno1        # <-- your physical NIC
    bridge-stp off
    bridge-fd 0
```

then `ifreload -a`.

### Tailscale (optional remote access)

The image ships `tailscaled` (enabled, not enrolled). To join the node to a
tailnet:

```console
$ sudo tailscale up            # add --advertise-tags=tag:... etc. as needed
```

No auth key is baked into the image; pass one at `tailscale up` time
(e.g. `--auth-key=file:/run/...`) if you want non-interactive enrollment.
Node state persists in `/var/lib/tailscale` across reboots, upgrades, and
rollbacks. `tailscale0` is independent of `vmbr0`; the PVE firewall does not
need to know about it. Check enrollment with `tailscale status`
(`Logged out.` until enrolled).

## Accepted risks

This image is a **lab/evaluation** build. The following are known and
accepted:

- **Single-release base, tracked deliberately** — trixie is a moving target
  only at point releases; rebuild after each point release or when PVE bumps.
  Verify `apt-cache policy` in build logs; the base rebuilds weekly via CI.
- **No Secure Boot** — the Proxmox kernel is not SB-signed. Do not enroll or
  expect MOKs.
- **Rollback is node-local** — `bootc rollback` never rewinds pmxcfs, VM
  disks, or ZFS state. Treat rollback as a hypervisor-only escape hatch.
- **Rollback never touches cluster state** — with a cluster, pmxcfs quorum
  rules apply unchanged on bootc; rolling image updates are one node at a
  time. (Clustering itself is out of scope for this image today.)
- **PVE apt repo guarantees nothing about bootc/composefs hosts** — PVE
  assumes it can package-manage the running system; we sidestep this by
  treating the image as the only package manager. Accepted for lab use.
- **`proxmox-kernel-helper` is diverted to `/bin/true`** — a future PVE
  behavior change masked by the diversion could go unnoticed. Build logs and
  the boot test are the safety net; revisit after PVE major upgrades.
- **The `debian-trixie` base is maintained in this repo** — we own its build,
  CI, and upstream-porting (ostree is built from source because trixie ships
  2025.2 and bootc needs ≥ 2025.3). If it breaks, this image breaks; treat the
  weekly base rebuild as part of this image's provenance. It is POC-grade
  like the rest of the stack — pin by digest once a build is verified (see
  below), and treat the image as lab-only.
- **No production support** — clustering, HA, QDevice, ZFS pool creation,
  guest provisioning, and production hardening are all out of scope.

## Provenance

| Item | Value |
|---|---|
| Base image | `ghcr.io/kevindurb/debian-trixie:latest` (multi-arch manifest list: linux/amd64 + linux/arm64; signed with the repo cosign key, rebuilt weekly and on relevant commits — see the image's `org.opencontainers.image.revision` label for the exact commit; built from this repository, see `containers/debian-trixie/`) |
| PVE archive keyring | `proxmox-archive-keyring-trixie.gpg` (bookworm+trixie keys), sha256 `136673be77aba35dcce385b28737689ad64fd785a797e57897589aed08db6e45` (verified at build time via curl + sha256sum -c) |
| Tailscale repo keyring | `sid.noarmor.gpg` (Tailscale Inc. package repository signing key, fingerprint `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868`), sha256 `3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39` (verified at build time via curl + sha256sum -c); repo `https://pkgs.tailscale.com/stable/debian` (suite `sid`) |
| Debian package set | Debian 13 (trixie) end to end — base, PVE 9 packages (`proxmox-ve`, `pve-manager`, `proxmox-kernel`) from `pve-no-subscription`, `tailscale` from the Tailscale `sid` suite — no cross-release pinning, no foreign-release packages. |

## Build verification

_Status as of 2026-12-29 (post-rebase onto `debian-trixie`): the rebased
image builds clean (no downgrades, all resolution within trixie + PVE),
`bootc container lint` passes, and the result boots and runs under
QEMU/KVM — see the base-image README for the base boot test. The 2026-12-21
verification below applies to the pre-rebase image and is retained for
historical context only._

Verified on this checkout, in QEMU/KVM (OVMF, q35, 2 vCPU, 4 GB RAM,
`-accel kvm -cpu qemu64` — note the PVE kernel does not boot with `-cpu
host` on this machine), booting the raw disk image produced by the commands
in "Deploy / boot test" below (boot-tested via a throwaway test variant
identical except for `/etc/network/interfaces` and `/etc/hosts` pointing at
the QEMU NIC/subnet, and an SSH public key injected at install time via
`--root-ssh-authorized-keys`):

- `systemctl is-system-running` → `running`; `systemctl --failed` empty
- `uname -r` → `7.0.14-37-pve` (exactly one `/usr/lib/modules/<kver>` tree)
- `pveversion` → `pve-manager/9.3.1/(…) (running kernel: 7.0.14-37-pve)`
- `pveproxy`, `pvedaemon`, `pve-cluster`, `pvestatd`, `pve-firewall`,
  `chrony`, `tailscaled` all `active`
- root `/` on composefs (`verity=require`), `/var` on ext4
- `modprobe zfs` succeeds; `zpool --version` → `zfs-2.4.4-pve1`
- `https://localhost:8006/` returns HTTP 200 (PVE web UI; self-signed cert)
- `dpkg -l` lists 692 packages; `dpkg --audit` clean

A weekly automated boot test runs in CI (`.github/workflows/boottest.yml`,
Sundays 10:30 UTC, plus manual dispatch): it installs
`ghcr.io/kevindurb/proxmox-ve:latest` to a raw disk, boots it under QEMU,
and asserts the common boot bar (multi-user boot, no failed units) plus the
PVE-specific checks in `tests/boottest/proxmox-ve/verify.sh` (PVE kernel,
`pveversion`, ZFS, and HTTP 200 from the web UI). The QEMU-network overlay
lives in `tests/boottest/proxmox-ve/overlay/`.
First full pass completed 2026-12-29.

### Historical: verification of the pre-rebase image (2026-12-21, superseded)

Verified on the pre-rebase build (Debian unstable base), QEMU/KVM (OVMF, q35,
4 vCPU, 8 GB RAM), booting the raw disk image produced by the commands in
"Deploy / boot test" below (boot-tested via a throwaway test variant
identical except for `/etc/network/interfaces` and `/etc/hosts` pointing at
the QEMU NIC/subnet, and an SSH public key injected at install time via
`--root-ssh-authorized-keys`):

- `systemctl is-system-running` → `running`; `systemctl --failed` empty (cold boot)
- `uname -r` → `7.0.14-35-pve` (exactly one `/usr/lib/modules/<kver>` tree)
- `pveversion` → `pve-manager/9.3.1/4cbab754a7da645d (running kernel: 7.0.14-35-pve)`
- `systemctl is-system-running`, `pveproxy`, `pvedaemon`, `pve-cluster`,
  `pvestatd`, `pve-firewall`, `pve-ha-crm`, `pve-ha-lrm`, `spiceproxy`,
  `chrony` all `active`
- `modprobe zfs` succeeds; `zpool --version` → `zfs-2.4.4-pve1`
- `/etc/pve` (pmxcfs) mounted as fuse
- `ip link show vmbr0` → bridge present, UP
- `https://localhost:8006/` returns HTTP 200 (PVE web UI; self-signed cert,
  no validity requirement)
- `apt-get update` works inside the guest; `dpkg -l` lists all PVE packages
- `bootc container lint` exits 0

Build command used for the verified image:

```console
$ sudo podman build -t localhost/proxmox-ve containers/proxmox-ve
```

Deploy/boot command used for the verified raw image (with test-only
`--root-ssh-authorized-keys`; a real deployment would use the real key):

```console
$ fallocate -l 16G proxmox-ve.raw
$ sudo podman run --rm --privileged --pid=host --net=host \
    -v /dev:/dev -v /var/lib/containers:/var/lib/containers \
    -v /var/tmp/proxmox-ve:/data localhost/proxmox-ve-boottest \
    bootc install to-disk --composefs-backend --via-loopback /data/proxmox-ve.raw \
      --filesystem ext4 --wipe --bootloader systemd \
      --root-ssh-authorized-keys /data/test_key.pub \
      --karg console=tty0 --karg console=ttyS0,115200n8
```

The production (non-test) image installs identically minus the
`-boottest` tag and minus the key unless you want remote access.
