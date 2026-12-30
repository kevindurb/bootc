## Why

Proxmox announced official Arm64 support for Proxmox VE (9.2+, day-one on
NVIDIA Grace/Vera, available via the same `pve-no-subscription` trixie repo).
The driver for this repo is Apple Silicon: the homelab's guests and the PVE
hypervisor should be buildable and runnable as arm64, alongside the existing
amd64 builds. The arm64 userland pieces are all present (Proxmox publishes
`proxmox-ve` 9.3.0, `proxmox-kernel-7.0.14-36-pve`, `zfsutils-linux` 2.4.4-pve1
for arm64; `debian:trixie` and `fedora/bootc:44` are multi-arch), but this
repo builds and publishes every image for linux/amd64 only.

## What Changes

- `debian-trixie`, `proxmox-ve`, `guest`, and `dev-scripts` SHALL build for
  `linux/amd64` and `linux/arm64`, built natively on the matching CI runner
  (`ubuntu-latest` / `ubuntu-24.04-arm`), published to shared tags
  (`latest`, dated, `sha`) as multi-arch manifest lists. Existing amd64
  consumers see no change. All other images stay amd64-only (`dev-scripts` is
  the one other arch-agnostic image: pure scripts, and already consumed by the
  arm64 `m1-macbook` build).
- `.github/workflows/reusable-build.yml` gains a multi-architecture mode:
  per-arch builds push arch-suffixed tags, then a manifest job assembles and
  signs the shared tags. Single-arch callers keep today's behavior. Per-arch
  build caches replace the shared `buildcache-<image>` tag.
- `.github/workflows/build.yml`: `debian-trixie`, `proxmox-ve`, `guest` build
  both arches; `proxmox-ve` still waits on `debian-trixie`.
- CI boot tests gain arm64 legs for `guest` and `proxmox-ve` on
  `ubuntu-24.04-arm` (qemu-system-aarch64 + AAVMF), mirroring the existing
  `ha-assist` leg. The PVE leg is expected to be fragile (the PVE arm64 kernel
  is validated on Grace/Vera, not on generic `qemu-virt`); it is added now per
  maintainer decision and may need iteration.
- Boot-test harness gains an arch-specific overlay mechanism
  (`overlay.<arch>/`) so the PVE leg can supply aarch64-correct
  `/etc/network/interfaces`, and the PVE `verify.sh` stops hard-coding the
  x86 NIC name `enp0s2`.
- `debian-trixie` base: `linux-image-generic` (amd64-only package) becomes
  arch-conditional (`linux-image-arm64` on arm64). Everything else in the base
  is arch-agnostic.
- Docs and specs updated: README provenance tables, `debian-trixie`,
  `proxmox-ve`, boot-testing specs; READMEs note the arm64 status and the
  PVE-under-emulation caveat.
- Out of scope: the `iso/` installer path (stays amd64), Asahi/m1-macbook and
  other arm64-only images (no changes), ISO/media builds for arm64 PVE.

## Capabilities

### New Capabilities
- `multi-arch-publish`: contract for publishing multi-arch images from this
  repository — native per-arch builds, arch-suffixed intermediate tags,
  shared tags as multi-arch manifest lists, cosign signing of the manifest.

### Modified Capabilities
- `debian-trixie-base`: the base SHALL build and publish for linux/amd64 and
  linux/arm64.
- `proxmox-ve-image`: the image SHALL build and publish for linux/arm64 (in
  addition to linux/amd64) from the arm64 base.
- `boot-testing`: the matrix SHALL additionally cover `guest` and
  `proxmox-ve` on arm64 on `ubuntu-24.04-arm`.
- `guest` has no spec in `openspec/specs/` yet (its capability is being
  introduced by the in-flight `guest-image` change, which explicitly defers
  ARM builds); the arm64 guest leg is covered by `multi-arch-publish` and
  `boot-testing` instead of a guest-image delta.

## Impact

- CI: `.github/workflows/reusable-build.yml`, `.github/workflows/build.yml`,
  `.github/workflows/boottest.yml`, `.github/workflows/reusable-boottest.yml`.
- Build inputs: `containers/debian-trixie/Containerfile` (arch-conditional
  kernel package); possible minor fixes in `containers/proxmox-ve` if arm64
  diverges (none expected — apt handles arch selection).
- Boot-test fixtures: `tests/boottest/proxmox-ve/overlay.arm64/`,
  `tests/boottest/proxmox-ve/verify.sh`.
- Published artifacts: `ghcr.io/kevindurb/{debian-trixie,proxmox-ve,guest}`
  become multi-arch manifest lists; existing amd64 consumers are unaffected;
  arm64 consumers (e.g. QEMU on Apple Silicon) can pull the same tags.
- Specs: new `multi-arch-publish`; deltas to `debian-trixie-base`,
  `proxmox-ve-image`, `boot-testing`.
- No change to image contents, runtime behavior, or the x86_64 build path.
