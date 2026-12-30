# debian-trixie

Bootc-native Debian 13 (trixie) base image — a vendored, trixie-targeted
equivalent of [bootcrew's debian-bootc](https://github.com/bootcrew/mono)
(built from `bootcrew/mono @ 52c66e41a3abe2862c0fec4dc374f7d58f39fba4`,
`debian/` + `shared/`). Exists so this repo's images (starting with
`containers/proxmox-ve`) can run a single Debian release end to end instead of
sid with trixie packages pinned on top.

- **Base**: `docker.io/library/debian:trixie` (stable; floats on `trixie`,
  refreshed by the weekly CI rebuild)
- **bootc** `1.17.5`, built from source (trixie has no `bootc` package)
- **ostree 2025.7 + libcomposefs 1.0.8**, built from source — trixie ships
  ostree 2025.2 (bootc requires ≥ 2025.3) and no composefs package at all
  (without it, `bootc install` fails with "composefs: enabled at runtime,
  but support is not compiled in"). Both are sha256-pinned; expect to keep
  them until trixie carries ostree ≥ 2025.3 *and* libcomposefs, then switch
  back to the distro packages — that is the end state to aim for.
- **DPKG is intact**: unlike upstream bootcrew, `/var/lib/dpkg` is preserved
  (upstream wipes all of `/var`), so `dpkg -l` and `apt` work out of the box.
- Builds are published to `ghcr.io/kevindurb/debian-trixie`
  (`latest`, dated, `sha` tags) by `.github/workflows/build.yml`; the
  shared tags are multi-arch manifest lists covering `linux/amd64` and
  `linux/arm64` (per-arch intermediates are tagged `<tag>-amd64` /
  `<tag>-arm64`).

## Build

```console
$ podman build -t localhost/debian-trixie containers/debian-trixie
```

Notes:

- Builds on linux/arm64 as well; CI publishes both architectures as a
  manifest list on the shared tags (the `-amd64`/`-arm64` suffixed tags are
  kept for per-arch pulls and debugging). On arm64 the kernel package is
  `linux-image-arm64` — `linux-image-generic` does not exist there — select
  it with `dpkg --print-architecture` as the Containerfile does.
- The builder stage compiles bootc (Rust) and ostree (C); expect several
  minutes even on a fast machine.
- Downloads: `debian:trixie`, two source tarballs (crates.io via cargo, the
  pinned ostree release tarball, sha256-verified in the Containerfile), and
  apt packages.

## Verify

```console
$ podman run --rm localhost/debian-trixie bootc container lint
$ podman run --rm localhost/debian-trixie sh -c 'dpkg --audit && dpkg -l | wc -l && apt-get update && bootc --version'
```

Expected lint result: `Checks passed: 11`, 3 warnings (non-empty `/run` and
`/tmp` from package postinst, `_ssh` group without a sysusers.d entry, and
`/var` content without tmpfiles.d — all inherited from Debian packages and
also present upstream).

Verified on 2026-12-29 on both arm64 and amd64 (native, KVM):
`bootc container lint` passes (11 checks), `dpkg -l` lists 335 packages,
`apt-get update` succeeds and hits only trixie/trixie-updates/trixie-security,
`bootc install to-filesystem` to a raw disk boots to `graphical.target` with
`/` on composefs (`verity=require`), `/var` on ext4,
`systemctl is-system-running` → `running`, `dpkg`/`apt` work inside the
installed system, and `bootc status` shows the composefs deployment with
systemd-boot as bootloader.

## Boot test

Same procedure as any bootc image. Example for QEMU (OVMF), amd64:

```console
$ fallocate -l 16G trixie.raw
$ podman run --rm --privileged --pid=host --net=host \
    -v /dev:/dev -v /var/lib/containers:/var/lib/containers -v "$PWD":/data \
    localhost/debian-trixie \
    bootc install to-disk --composefs-backend --via-loopback /data/trixie.raw \
      --filesystem ext4 --wipe --bootloader systemd \
      --karg console=tty0 --karg console=ttyS0,115200n8
$ qemu-system-x86_64 -enable-kvm -machine q35 -cpu host -m 4096 \
    -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd \
    -drive if=pflash,format=raw,file=OVMF_VARS.fd \
    -drive file=trixie.raw,format=raw,if=virtio \
    -netdev user,id=n0,hostfwd=tcp::8022-:22 -device virtio-net-pci,netdev=n0 \
    -display none -serial stdio
```

The stock Debian kernel (`linux-image-generic`, 6.12) is what boots; derived
images replace it as needed (the `proxmox-ve` image installs the PVE kernel).

## Deviations from upstream bootcrew recipe

All four are deliberate; everything else is intended to track upstream
byte-for-byte (provenance headers in each file name the upstream commit):

1. Base `debian:unstable` → `debian:trixie`.
2. `shared/bootc-rootfs.sh`: preserves `/var/lib/dpkg` across the `/var` wipe
   and recreates `/var/lib/apt/lists/partial`, `/var/cache/apt/archives/partial`,
   `/var/log/apt`.
3. `ostree` and `libcomposefs` are built from source (ostree 2025.7,
   libcomposefs 1.0.8, both sha256-pinned): trixie ships ostree 2025.2
   (bootc needs >= 2025.3) and has no composefs packages at all. Without
   composefs, `bootc install` fails at deployment with
   "composefs: enabled at runtime, but support is not compiled in".
   `ostree`/`libostree-dev` are not installed from apt.
4. `shared/initramfs.sh`: resolves `--kver` from the single
   `/usr/lib/modules/<kver>` directory (upstream's bare `dracut` call defaults
   to the *host* kernel, which fails inside containers).
5. `/usr/etc` (ostree's grub-generator dropin) is removed — `/usr/etc` is a
   bootc implementation detail `bootc container lint` rejects.

Upstream bug carried along: `ARG BOOTC_BUILD_SELINUX` needs no default here,
but `shared/build.sh` runs under `set -u`, so the Containerfile sets it to
empty explicitly.

## Maintenance

- **Weekly rebuilds** pick up trixie point releases via the floating
  `debian:trixie` tag. Derived images (e.g. `proxmox-ve`) should rebuild after.
- **Pins to bump deliberately**: `BOOTC_VERSION` in `shared/build.sh`,
  `OSTREE_VERSION`/`OSTREE_SHA256` in the Containerfile. Verify upstream bootc
  release notes and ostree release notes before bumping either.
- **Upstream drift**: if bootcrew improves `debian/` or `shared/`, port the
  change by hand; do not re-vendor wholesale without re-reviewing the four
  deviations above.
- **Drop ostree-from-source** once trixie carries ostree ≥ 2025.3.
