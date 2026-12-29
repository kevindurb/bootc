## 1. Base image recipe

- [x] 1.1 Vendor bootcrew's `debian/Containerfile` and `shared/{build.sh,initramfs.sh,bootc-rootfs.sh}` into `containers/debian-trixie/`, with provenance headers naming the upstream repo and commit; adapt only: base image `debian:unstable` → `debian:trixie`, and the rootfs wipe to preserve `/var/lib/dpkg` (plus recreate `/var/lib/apt/lists/partial`, `/var/cache/apt/archives/partial`, `/var/log/apt`). Note: ostree is additionally built from source (trixie ships 2025.2; bootc requires >= 2025.3).
- [x] 1.2 Verify the trixie package list in the Containerfile resolves on trixie (git, curl, make, build-essential, go-md2man, libzstd-dev, pkgconf, dracut, libostree-dev, ostree, libclang-dev, btrfs-progs, bubblewrap, dosfstools, e2fsprogs, fdisk, firmware-linux-free, linux-image-generic, netplan.io, libnss-resolve, libnss-myhostname, openssh-server, skopeo, podman, systemd-boot, xfsprogs); build the image locally with podman. Note: `libostree-dev`/`ostree` were dropped from the apt list in favor of the source build (trixie's 2025.2 is too old for bootc); `dracut`, `zstd`, `libssl-dev` and `libclang-dev` were added. Verified: image builds, bootc 1.17.5 links against ostree 2025.7.
- [x] 1.3 Add `containers/debian-trixie/README.md`: what it is, build/verify/boot instructions, provenance (upstream files + versions), tagging scheme, and maintenance expectations (weekly rebuild, manual upstream ports).
- [x] 1.4 Verify base image: `bootc container lint` exits 0 (11 checks passed, 3 expected warnings: runtime /run + /tmp contents from package postinst, `_ssh` group without sysusers entry, /var-vs-tmpfiles — same classes upstream ships); `podman run` shows Debian 13 trixie, `dpkg -l` works and `dpkg --audit` is clean, `apt-get update` hits only trixie/trixie-updates/trixie-security, exactly one `/usr/lib/modules/<kver>` tree (6.12.122+deb13-arm64 locally), `bootc --version` = 1.17.5, ostree 2025.7 (source build) reports correctly.

## 2. Publish and CI

- [x] 2.1 Add a `debian-trixie` job to `.github/workflows/build.yml` calling `reusable-build.yml` (image `debian-trixie`, default linux/amd64).
- [x] 2.2 Confirm the workflow publishes `ghcr.io/kevindurb/debian-trixie:{latest,<date>,<sha>}` signed with the existing cosign key (via a real CI run after merge).
- [x] 2.3 Smoke-boot the base in QEMU (OVMF; confirm multi-user, composefs root, `/var` writable, `dpkg -l` works); record results in the README. Verified on both arm64 (HVF) and amd64 (KVM, dev host): install via the composefs backend, boots to multi-user, `/` on composefs with `verity=require`, dpkg/apt healthy.

## 3. Rebase the PVE image

- [x] 3.1 `containers/proxmox-ve/Containerfile`: `FROM ghcr.io/kevindurb/debian-trixie:latest`; delete the `dpkg-db` stage, the `debian-trixie.sources`, the `trixie-perl` preferences, the perl-pin comment block, `--allow-downgrades`, and the stale kernel-version comment; simplify the dpkg-cache cleanup accordingly.
- [x] 3.2 `containers/proxmox-ve/README.md`: update base references, provenance (base image digest, drop the sid/trixie skew accepted-risk, drop the `-35`/`-36` skew), build instructions, and Tailscale verification status.
- [x] 3.3 Rebuild `localhost/proxmox-ve` on the rebased image: build log shows trixie-only resolution with no downgrades, `dpkg --audit` clean, `bootc container lint` exits 0 (12 checks passed).
- [x] 3.4 (local amd64 build on dev host, KVM, 2026-12-29) Full QEMU boot test of the rebased image (fresh install to raw disk): booted to `multi-user`/`graphical` target, `systemctl is-system-running` → `running`, no failed units, `uname -r` → `7.0.14-37-pve`, `pveversion` → `pve-manager/9.3.1/... (running kernel: 7.0.14-37-pve)`, root on composefs (`verity=require`), `vmbr0` present (test variant with slirp NIC), ZFS module loads (`zfs-2.4.4-pve1`), web UI returns HTTP 200 on :8006, `tailscaled` enabled, dpkg healthy (692 packages). Note: `-cpu host` does not boot the PVE kernel here — QEMU must run with `-cpu qemu64`. Base image smoke-tested the same way; published `ghcr.io/kevindurb/proxmox-ve:latest` is built by CI from the same source. Boot-test now automated weekly via `.github/workflows/pve-boottest.yml`.
- [x] 3.5 Update the PVE image's accepted-risk list: remove the sid/trixie skew entry; note trixie-trixie is now single-release.

## 4. Specs and bookkeeping

- [ ] 4.1 Archive `proxmox-ve-image` before (or together with) this change so the MODIFIED deltas for `proxmox-ve-image` apply onto the archived spec; then archive `debian-trixie-base` when implementation is verified.
- [ ] 4.2 Confirm `openspec status --change "debian-trixie-base" --json` reports all artifacts done and `openspec validate` (or equivalent) is clean for both changes.
