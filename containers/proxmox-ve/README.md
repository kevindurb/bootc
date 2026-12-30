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
- **Networking**: `ifupdown2` + `/etc/network/interfaces` (replaces the base image's netplan/systemd-networkd). The image ships **no external interface and no bridge** — networking (including `vmbr0`) is seed-provided at first boot
- **cloud-init**: installed and enabled (`cloud-init.target`); NoCloud-only datasource, ENI (ifupdown) network rendering, seeded at first boot (hostname, users, SSH keys, network, `/etc/hosts`)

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

> For automated boot tests, a throwaway variant image is used: identical to
> the release image except `/etc/network/interfaces` uses the QEMU NIC
> (`enp0s1` on arm64, `enp0s2` on x86_64; slirp subnet `10.0.2.0/24`) with a
> static address, `/etc/hosts` maps `pve` to `10.0.2.15`, and a
> `90-boottest-no-network.cfg` drop-in disables cloud-init network
> configuration so the static config is the only one. The automated boot
> test attaches no seed; the seed path is verified manually (see
> "Build verification").

The image ships **no bridge and no external interface configuration** —
**a seed is required**, see "First-boot provisioning" below. Alternatively
drop your own bridge stanza into `/etc/network/interfaces.d/`, or disable
cloud-init networking in a drop-in (like the boot-test overlay does) and
manage networking entirely by hand.

## First-boot provisioning (cloud-init)

The image ships `cloud-init` (from trixie), enabled via
`cloud-init.target`. A seed supplied at first boot sets the node's
identity; **nothing about the site's LAN layout is baked into the
image** — there is no bridge, no address, and no `vmbr0` anywhere in it.
`vmbr0` exists only if a seed (or the operator) creates it.

**A seed is required.** Booting without one is not supported: cloud-init
finds no datasource and the boot stalls in `networking.service` (the
DHCP fallback cannot complete; see below). The automated boot test uses an
image variant with a static NIC config and a `cloud-init` drop-in that
disables cloud-init networking entirely (see
`tests/boottest/proxmox-ve/overlay*/`); that is the supported way to boot
without a seed.

Key properties:

- **NoCloud only** — the datasource list is `[NoCloud, None]`
  (`/etc/cloud/cloud.cfg.d/99-nocloud.cfg`). cloud-init never probes
  network metadata services.
- **ENI renderer** — a seed's `network-config` is rendered as ifupdown
  stanzas into `/etc/network/interfaces.d/50-cloud-init` (no `.cfg`
  extension), picked up by the `source` line in `/etc/network/interfaces`
  and applied by ifupdown2. No second network stack appears; `vmbr0` is
  defined exactly once, by the seed.
- **`manage_etc_hosts: localhost` is deliberate** — cloud-init manages only
  the loopback lines of `/etc/hosts` (it still auto-adds `127.0.1.1
  <hostname>`); the seed owns the node's hostname → IP line. PVE requires
  the node hostname to resolve at every boot, so the seed **must** carry
  that entry.
- **Seed beats image default** — a seed's hostname/users/keys/network
  override the image's `pve` default.
- **Growpart/resizefs are disabled** — the root is composefs, which can
  never be resized in place; the modules only failed noisily on every
  boot.
- **SSH host keys** are generated by cloud-init on first boot; no keys are
  baked into the image.

### Seed contract

A complete seed (NoCloud CIDATA ISO, e.g. built with `cloud-localds`):

`user-data`:

```yaml
#cloud-config
hostname: pve-01
users:
  - name: admin
    sudo: ALL=(ALL) NOPASSWD:ALL
    ssh_authorized_keys:
      - ssh-ed25519 AAAA... admin@example
write_files:
  - path: /etc/hosts
    append: true
    content: |
      192.168.42.31 pve-01
```

`meta-data`:

```yaml
instance-id: pve-01
local-hostname: pve-01
```

`network-config` (defines `vmbr0` on the real NIC — adjust NIC name and
addresses to the site):

```yaml
version: 2
ethernets:
  eno1:
    dhcp4: false
    dhcp6: false
bridges:
  vmbr0:
    interfaces: [eno1]
    addresses: [192.168.42.31/24]
    gateway4: 192.168.42.1
    parameters:
      stp: false
```

Rendering notes (verified against `cloud-init` 25.1):

- Member NICs **must be declared** under `ethernets` (with `dhcp4: false`)
  or the ENI renderer crashes with a `KeyError` in `_render_interfaces`.
- Use `gateway4`, not `routes:` — the ENI renderer renders `routes:` as a
  `post-up route add ...` command, but the image has no `net-tools`
  (`route`), so the route would silently never be added. `gateway4` is
  deprecated upstream (removal slated for cloud-init 27.4) but renders an
  ifupdown-native `gateway` directive that works.
- `stp: false` renders as `bridge_stp off`. `forward-delay: 0` is dropped
  by the renderer (falsy values are skipped); omit it.
- Rendering emits the file as `/etc/network/interfaces.d/50-cloud-init`
  (no extension) with the member NIC on `inet manual` and `lo` duplicated
  (harmless ifupdown2 warning at boot).
- A seed that should **not** touch networking must say so explicitly in
  `network-config`:

  ```yaml
  config: disabled
  ```

  Without it, a seed that omits `network-config` triggers cloud-init's
  built-in DHCP fallback, whose `dhclient` cannot complete inside this
  image (AppArmor) and stalls the boot. Seeds that want no network
  changes must carry `config: disabled`.

Build and attach the ISO:

```console
$ cloud-localds --network-config=network-config seed.iso user-data meta-data
$ qemu-system-x86_64 ... -drive file=seed.iso,media=cdrom
```

(or pass `ds=nocloud` — or `ds=nocloud;s=<path>` — on the kernel command
line; `/var/lib/cloud/seed/nocloud` also works.)

Notes:

- `append: true` on the `/etc/hosts` entry preserves the image's loopback
  lines; PVE fails quorum without the node line, so don't drop it.
- `write_files` entries are applied before the network comes up, so the
  node line is present from the first boot.
- cloud-init state lives in `/var/lib/cloud`, which persists across
  reboots, upgrades, and rollbacks: provisioning happens once, at first
  boot; rollbacks do not re-run it.
- Cloud-init logs contain no datasource errors on a seeded boot;
  `cloud-init status --long` reports `done`/`done` with no errors.
- The automated boot test injects SSH keys via `bootc install
  --root-ssh-authorized-keys` and attaches **no** seed, with cloud-init
  networking disabled in the test overlay; the seed path is verified
  manually (see "Build verification").

### Upgrading existing deployments

This image previously shipped a static `vmbr0` stanza in
`/etc/network/interfaces`. That stanza is gone: the shipped file now
carries only loopback and the `interfaces.d` source line, and there is no
baked-in LAN layout anywhere in the image. Before rebooting into this
image, **back up `/etc/network/interfaces`** and re-create your bridge —
either in `/etc/network/interfaces.d/` (e.g. `vmbr0.cfg`) or via a seed's
`network-config`. If the old file was edited in place, the
3-way `/etc` merge at upgrade time will surface it as a conflict, or the
bridge silently disappears if the merge takes the image version.

## Tailscale (optional remote access)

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

_Status as of 2026-12-30: the image builds clean (no downgrades; all
resolution within trixie + PVE), `bootc container lint` exits 0 with the
usual non-fatal warnings (~3: non-empty /run and /tmp, `_ssh`/`rdma` sysusers
and tmpfiles gaps — all inherent to the Debian packages and also present
upstream). Verified end-to-end on the arm64 build under QEMU (HVF, `virt`
machine, 4 vCPU / 4 GB), installing to a raw disk and booting that disk
three times — once per seed scenario:_

- **Seedless variant** (boot-test overlay: static NIC config +
  `90-boottest-no-network.cfg` disabling cloud-init networking, no seed):
  boots to multi-user; `enp0s1` comes up from the overlay (`10.0.2.15/24`),
  no `interfaces.d/` entries added by cloud-init; `cloud-init status` →
  `done` with no errors and an empty `errors: []`; no units failed;
  `pve-cluster`/`pveproxy`/`pvedaemon`/`pvestatd` all active; `is-system-running`
  → `running` after boot settles. A bare boot with no seed and no overlay
  is **unsupported**: the DHCP fallback cannot complete (AppArmor blocks
  dhclient) and `networking.service` never finishes.
- **Identity-only seed** (fixed hostname, one test user with an SSH key,
  `/etc/hosts` line via `write_files`, `network-config` with
  `{config: disabled}`): system boots, the seeded hostname is set, SSH with
  the seeded key works (as root and as the test user), `/etc/hosts` gains
  the seeded line plus cloud-init's `127.0.1.1` entry,
  `getent ahostsv4 $(hostname)` returns the seeded address,
  `/etc/network/interfaces.d/` remains empty, `pve-cluster` and friends are
  all `active`, `cloud-init status` → `done`, no failed units.
- **Network bridge seed** (`network-config` with `bridges.vmbr0` static on
  `10.0.2.15/24`, `gateway4`; member NIC declared under `ethernets:` as
  required by the ENI renderer): `interfaces.d/50-cloud-init` is written with
  the expected stanzas (`iface enp0s1 inet manual`, `auto vmbr0`,
  `iface vmbr0 inet static ... gateway 10.0.2.2`), `vmbr0` comes up with the
  seeded address and default route, SSH works to it, `getent ahostsv4
  $(hostname)` returns the seeded address, PVE services active,
  `cloud-init status` → `done`, no errors, no failed units.

Notes from that testing, baked into the image and this doc:

- `gateway4` (deprecated) is what the ENI renderer supports natively;
  `routes:` renders as `post-up route add ...`, which cannot work — this
  image ships no `net-tools`. The renderer's `bridge_fd: 0` output is dropped
  (falsy values are skipped); `stp: false` renders correctly as
  `bridge_stp off`.
- cloud-init's default renderer order prefers `eni`, so no renderer pinning
  is needed; pinning via `network: {renderers: [...]}` is actively harmful
  (it is parsed as a network *config*) — do not add it.
- `growpart`/`resizefs` cannot work on a composefs root and only logged
  errors; both modules are removed from `cloud_init_modules` in the drop-in.
- `ssh-authkey-fingerprints` hard-failed on the missing default `debian`
  user; `no_ssh_fingerprints: true` in the drop-in avoids that fatal error.
- Only arm64 was re-verified end-to-end locally; the weekly x86_64 boot
  CI leg exercises the same code path.

A weekly automated boot test runs in CI (`.github/workflows/boottest.yml`,
Sundays 10:30 UTC, plus manual dispatch): it installs
`ghcr.io/kevindurb/proxmox-ve:latest` to a raw disk, boots it under QEMU,
and asserts the common boot bar (multi-user boot, no failed units) plus the
PVE-specific checks in `tests/boottest/proxmox-ve/verify.sh` (PVE kernel,
`pveversion`, ZFS, and HTTP 200 from the web UI). The QEMU-network overlay
lives in `tests/boottest/proxmox-ve/overlay/`.
The boot test injects SSH keys via `bootc install --root-ssh-authorized-keys`
and attaches **no** seed, booting the overlay variant (static NIC + cloud-init
networking disabled); the seed path is verified manually (see below).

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
