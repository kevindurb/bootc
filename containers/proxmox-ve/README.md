# proxmox-ve

Bootable, composefs/ostree-based **Proxmox VE 9** hypervisor image for
**lab/evaluation use only**. Built from this repository as an OCI image and
deployed with `bootc` — whole-image atomic upgrades and rollbacks, no
in-place package mutation.

- **Base**: `ghcr.io/bootcrew/debian-bootc:latest` (Debian unstable/forky)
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

(or `cd containers/proxmox-ve && sudo podman build -t localhost/proxmox-ve .`)

Notes on what the build does and why:

- The bootcrew base image ships **no dpkg database** (`/var` is wiped by
  `bootc-rootfs.sh`). The Containerfile therefore recreates a dpkg status in a
  throwaway `dpkg-db` stage using the *same* snapshot the base was built from
  (`debian:unstable-20261218` + snapshot.debian.org @ 20261218T000000Z) and
  copies only `/var/lib/dpkg` into the final image. This is what makes
  `apt-get`/`dpkg -l` work inside the image.
- PVE's trixie packages are built against trixie's Perl (`perlapi-5.40.1`)
  while the unstable base carries perl 5.44. A targeted pin
  (`*perl* → trixie, priority 1001` in `/etc/apt/preferences.d/trixie-perl`)
  keeps the PVE dependency chain resolvable; everything else stays on
  unstable. Downgrades: `perl-base`, `libtext-charwidth-perl`.
- The `proxmox-kernel-helper` / `proxmox-boot-tool` / `zz-proxmox-boot`
  hooks are diverted to `/bin/true` before any PVE package is installed —
  they manage legacy ESP/GRUB boot entries and would fight bootc's boot path.
- The PVE enterprise repo (`enterprise.proxmox.com`) that `proxmox-ve` pulls
  in by default is removed; this image uses `pve-no-subscription` only.
- `/var/lock → /run/lock`, `/var/mail → /var/spool/mail` and the various
  package-created `/var` directories that the wiped base lacks are recreated
  so daemons (pvedaemon, pveproxy, dpkg, apt) work at runtime.
- A local AppArmor override for `chronyd` (`/etc/apparmor.d/local/usr.sbin.chronyd`)
  grants the disconnected-path notify/journal writes this kernel enforces;
  without it chrony exits at startup (`Could not send notification to
  $NOTIFY_SOCKET`).
- chrony is enabled and `systemd-timesyncd` masked (Debian enables timesyncd
  by default; two NTP clients are worse than one).
- The official Tailscale apt repo (`https://pkgs.tailscale.com/stable/debian`,
  `sid` suite — no `trixie`-specific dependencies, matches the unstable
  base) is added with its keyring pinned by sha256 at build time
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

Lint (verified in this tree):

```console
$ sudo podman run --rm localhost/proxmox-ve bootc container lint
# ... "Checks passed: 12", "lint exit=0"
# (2 remaining warnings are expected: dpkg-shipped files under /var have no
#  tmpfiles.d entries, and a few legacy passwd/group entries like `ceph` have
#  no sysusers.d entries — both inherent to Debian packages.)
```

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

- **Debian unstable base with trixie-pinned PVE packages** — sid is a moving
  target and PVE packages target trixie; a future sid transition can break
  co-installability. Rebuild deliberately; verify `apt-cache policy` in
  build logs; revisit pinning if this grows beyond lab use.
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
- **bootcrew base is a POC** with a daily-rebuild cadence — pin by digest
  once a build is verified (see below), and treat the image as lab-only.
- **No production support** — clustering, HA, QDevice, ZFS pool creation,
  guest provisioning, and production hardening are all out of scope.

## Provenance

| Item | Value |
|---|---|
| Base image (pulled 2026-12-21) | `ghcr.io/bootcrew/debian-bootc:latest` @ `sha256:95e8d57037b9c44d8061121d718b53a43e369c96dd536fe01b5234ac8d9066a0` (created 2026-12-21, linux/amd64) |
| dpkg-db stage base | `debian:unstable-20261218` (snapshot `20261218T000000Z`; matches the base image's apt snapshot) |
| PVE archive keyring | `proxmox-archive-keyring-trixie.gpg` (bookworm+trixie keys), sha256 `136673be77aba35dcce385b28737689ad64fd785a797e57897589aed08db6e45` (verified at build time via `ADD --checksum`) |
| Tailscale repo keyring | `sid.noarmor.gpg` (Tailscale Inc. package repository signing key, fingerprint `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868`), sha256 `3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39` (verified at build time via `ADD --checksum`); repo `https://pkgs.tailscale.com/stable/debian` (suite `sid`) |
| Verified image | `ae5b2dfccf0d91fb01f694980633c577bd2e2422a0604d3df29fa1ebb6634b8a` (`sha256:36a95dfa4c358e8eaaefeede1c915069011027123823cc00e6f552d93ea749af`, built 2026-12-21) |
| Debian package set | unstable @ 2026-12-18 snapshot (from base) + PVE trixie (proxmox-ve 9.3.0, pve-manager 9.3.1, proxmox-kernel 7.0.14-35-pve) |

## Build verification (2026-12-21)

Tailscale addition (rebuilt 2026-12-21, not boot-tested): the image builds,
`bootc container lint` exits 0 (same 2 expected warnings), the build log
shows `sid InRelease` fetched from `pkgs.tailscale.com` and
`tailscale 1.106.6` installed from it, `apt-cache policy tailscale` shows
`Candidate: 1.106.6` from `pkgs.tailscale.com`, `dpkg -l tailscale` shows
the package installed, and `systemctl is-enabled tailscaled.service` →
`enabled`. The QEMU boot test was **not** re-run for the Tailscale addition;
`tailscale status` on a booted node and tailnet enrollment remain unverified.
The rebuilt image carries kernel `7.0.14-36-pve` (the `-35` references below
are from the earlier verified build).

Verified on this checkout, in QEMU/KVM (OVMF, q35, 4 vCPU, 8 GB RAM,
`-enable-kvm`), booting the raw disk image produced by the commands above
(note: boot-tested via a throwaway test variant identical except for
`/etc/network/interfaces` and `/etc/hosts` pointing at the QEMU NIC/subnet,
and an SSH public key injected at install time via `--root-ssh-authorized-keys`):

- `systemctl is-system-running` → `running`; `systemctl --failed` empty (cold boot)
- `uname -r` → `7.0.14-35-pve` (exactly one `/usr/lib/modules/<kver>` tree)
- `pveversion` → `pve-manager/9.3.1/4cbab754a7da645d (running kernel: 7.0.14-35-pve)`
- `systemctl is-system-running`, `pveproxy`, `pvedaemon`, `pve-cluster`,
  `pvestatd`, `pve-firewall`, `pve-ha-crm`, `pve-ha-lrm`, `spiceproxy`,
  `chrony` all `active`
- `modprobe zfs` succeeds; `zpool --version` → `zfs-2.4.4-pve1`
  (ZFS modules live in `/usr/lib/modules/7.0.14-35-pve/zfs/`)
- `/etc/pve` (pmxcfs) mounted as fuse
- `ip link show vmbr0` → bridge present, UP
- `https://localhost:8006/` returns HTTP 200 (PVE web UI; self-signed cert,
  no validity requirement)
- `apt-get update` works inside the guest; `dpkg -l` lists all PVE packages
- `bootc container lint` exits 0 (`Checks passed: 12`; see notes above)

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
