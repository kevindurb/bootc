# Design

## Context

This repo builds bootable OCI images (Fedora Kinoite-based today) deployed
via bootc. See `proposal.md` for motivation. The target is a lab Proxmox VE
hypervisor for evaluation, not a production fleet host.

Constraints that shape the design:

- Proxmox VE is Debian-only; there is no supported PVE install on Fedora or
  via `dnf`. The image must therefore be Debian-based.
- Proxmox VE 9.x targets Debian 13 (trixie); the bootcrew base this design
  adopts is Debian **unstable** (forky/sid). The combination is deliberate:
  the user explicitly chose `FROM ghcr.io/bootcrew/debian-bootc` (booter
  bootc v1.17.5, composefs, daily-built, multi-arch, Apache-2.0) over a
  hand-rolled or trixie-pinned base.
- `ghcr.io/bootcrew/proxmox-ve-bootc` does not exist; the existing
  DaemonCores project exists but is Developer Alpha with red CI and broken
  installer ISOs — rejected as a base, useful as a reference for which PVE
  packages need repacking.
- bootc images carry their kernel and initramfs in `/usr/lib/modules/<kver>`;
  Debian's stock kernel layout (`/boot`, initramfs-tools) does not match, so
  the standard Debian boot path must be replaced with a dracut+bootc-module
  initramfs, as bootcrew does.
- This repo has no Debian/PVE CI today; validation for this change is a
  manual QEMU boot test.

## Goals / Non-Goals

**Goals:**

- A Containerfile at `containers/proxmox-ve/Containerfile` producing
  `localhost/proxmox-ve` that passes `bootc container lint` and boots in
  QEMU to a working Proxmox VE 9 web UI.
- Booted kernel is the Proxmox kernel; ZFS module available.
- PVE-native networking (ifupdown2, vmbr0).
- Documented, repeatable build + boot-test procedure in the image's README.

**Non-Goals:**

- Production readiness, HA, clustering, ZFS pool creation, guest provisioning.
- Installer media, ISO generation, signed/Secure Boot chain.
- CI integration or publishing to a registry (deferred; can be a follow-up).
- Rebuilding the PVE kernel or the PVE apt packages from source.
- Matching DaemonCores' package rebuilds (they rebuild PVE packages from
  source for their own `+bootcN` flavor; we consume stock `.deb`s and only
  divert the boot-time hooks).

## Decisions

### D1. Base: `ghcr.io/bootcrew/debian-bootc:latest` (unstable), not trixie

User-explicit choice. PVE no-subscription repo (trixie) is layered on top.
Risk is carried consciously; see Risks. The alternative (forfeiting the
bootcrew base for a trixie fork of the mono repo) is more work for unclear
gain at lab scale. Pin by digest in the Containerfile once the first build
is known-good; until then float on `latest` and record the digest in the
build log.

### D2. Kernel: stock `proxmox-kernel-<ver>-pve` from PVE repos, ZFS included

The PVE kernel ships the ZFS module in-tree and is what the Proxmox userland
is tested against. Alternatives considered: Debian kernel + `zfs-dkms` at
image-build time (works, but off the PVE support matrix and DKMS-in-image is
fragile); building the PVE kernel from source (unjustified effort now, and
DaemonCores' territory). Consequences:

- `apt install proxmox-kernel-7.0-*` (or the current meta from
  `proxmox-default-kernel`; pin an explicit version in the Containerfile
  once chosen).
- Debian's `linux-image-*` must NOT ship in the final image: exactly one
  `/usr/lib/modules/<kver>` tree, matching the PVE kernel.
- `vmlinuz` must be copied from `/boot/vmlinuz-<kver>` to
  `/usr/lib/modules/<kver>/vmlinuz` (bootc/composefs convention; Debian
  doesn't populate that path).
- No Secure Boot: the PVE kernel is not SB-signed.

### D3. Neutralize Proxmox's boot tooling, keep everything else stock

`proxmox-kernel-helper` (triggers `proxmox-boot-tool`) rewrites bootloader
entries for Debian's ESP/grub world and will corrupt or fight the bootc
boot path. It (and, if present, `proxmox-boot-tool`) gets diverted to
`/bin/true` via `dpkg-divert --local --rename --add` before any PVE kernel
package installation, so postinst hooks succeed as no-ops. All other PVE
packages are installed unmodified. Alternative considered: rebuilding the
kernel-helper package (DaemonCores approach) — rejected as out of scope;
diverting achieves the same at near-zero maintenance.

### D4. initramfs via dracut with the `bootc` module, for the PVE kver only

bootcrew's `initramfs.sh` pattern, adapted to target the PVE kernel
explicitly (not "last directory in /usr/lib/modules"). Debian's
initramfs-tools output is not used. This is what makes the system capable of
mounting the composefs root.

### D5. Networking: ifupdown2 + `/etc/network/interfaces`, vmbr0; drop netplan/networkd

PVE 9's installer, UI and `pve-cluster` tooling assume ifupdown2 semantics
(`ifreload`, `/etc/network/interfaces.d`). Netplan/systemd-networkd would
leave the PVE network UI decorative. Removal, not coexistence — having two
network managers is worse than either. `vmbr0` is defined as a static bridge
on the primary NIC with DHCP/static address decided at deploy time (a
sensible static default is documented, overridable per install).

### D6. Root on composefs; ZFS for guests only

Root stays the bootc default (composefs/ostree, read-only `/usr`, 3-way
merged `/etc`, persistent `/var`). Guest disks live on a ZFS pool created at
deploy time on secondary disks (`zpool create ...`, registered with PVE as a
`zfspool` storage). No ZFS-on-root, no `/etc/zfs` on the image path beyond
what `zfsutils-linux` ships. pmxcfs (`/etc/pve`, FUSE, backed by
`/var/lib/pve-cluster`) rides on the persistent `/var` — correct behavior
for both upgrades and rollback.

### D7. Build orchestration stays minimal

A `containers/proxmox-ve/Containerfile` (+ README) in this repo, built with
plain `podman build`, mirroring how other images in this repo are defined.
No CI, no registry push, no signing policy changes in this change. A QEMU
boot check is a documented manual procedure in the README (raw disk via
`bootc install to-disk` or bootc-image-builder), not automation.

### D8. Layering and writable-state boundary

- Image-owned: everything under `/usr`, PVE package payload, boot entries.
- `/etc`: 3-way merged; first boot may set hostname, `/etc/hosts` mapping
  (PVE refuses nodes resolving to loopback), and `/etc/network/interfaces`
  if a site-specific config is dropped in.
- `/var`: fully persistent; holds `/var/lib/pve-cluster`, guest configs,
  ZFS on-vdev state (pool metadata lives on the guest-disk pool, not root).

## Risks / Trade-offs

- **sid + trixie repo skew**: sid is a moving target and PVE packages target
  trixie; a future sid transition can break co-installability. → Pin by tag,
  rebuild deliberately, verify `apt-cache policy` in build logs; revisit
  pinning if this grows beyond lab use.
- **No Secure Boot**: PVE kernel is unsigned for SB. → Accepted; document.
  Do not enroll/expect MOK.
- **Rollback is node-local**: it never rewinds pmxcfs, VM disks, or ZFS.
  → Document; treat rollback as a hypervisor-only escape hatch.
- **Cluster caveats** (future): 2-node clusters need a QDevice; pmxcfs
  quorum rules apply unchanged on bootc; rolling image updates one node at a
  time. Out of scope here, but the design must not preclude it — it doesn't.
- **PVE apt repo guarantees nothing about bootc/composefs hosts**: e.g.
  PVE assumes it can package-manage the running system; we sidestep by
  treating the image as the only package manager. → Accepted for lab use.
- **`proxmox-kernel-helper` diversion** may silently mask a future PVE
  behavior change. → Build logs and boot test are the safety net; revisit
  after PVE major upgrades.
- **bootcrew base unmaintained cadence / POC status**: daily rebuilds exist,
  but the project is explicitly a POC. → The image is lab-only anyway; we
  pin by digest once verified.

## Migration Plan

Nothing to migrate — new image, new directory. Adoption path for a future
host: build → `bootc install` to disk or `bootc switch` an existing booted
bootc host → reboot → `pveversion` → add ZFS pool → create VM. Rollback:
`bootc rollback && systemctl reboot`; root returns to prior deployment,
`/var` (cluster state, VM disks, ZFS) is untouched.

## Open Questions

- Exact pin for the base image digest (record at first successful build;
  cannot be known in advance).
- Whether to publish the image to a registry this user controls
  (`ghcr.io/<user>/proxmox-ve`) once stable — deferred to a follow-up change.
- Whether the QEMU boot check should become a small script in `scripts/`
  (currently: documented manual steps only).
