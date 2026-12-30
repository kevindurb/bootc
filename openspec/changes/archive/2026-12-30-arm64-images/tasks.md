## 1. Base image arch support

- [x] 1.1 In `containers/debian-trixie/Containerfile`, select the kernel package by architecture (`linux-image-generic` on amd64, `linux-image-arm64` on arm64) via `dpkg --print-architecture`
- [x] 1.2 Build the arm64 base locally or via CI dispatch; confirm `bootc container lint` passes and `uname -m` is `aarch64` in a booted instance (or at minimum `dpkg-architecture` output is clean in the build log)
- [x] 1.3 Update `containers/debian-trixie/README.md` provenance/build docs for the arm64 build and manifest-list publication

## 2. Multi-arch publish in CI

- [x] 2.1 Extend `.github/workflows/reusable-build.yml` with an `arches` input (comma-separated, default `linux/amd64`) and a per-arch build matrix; push per-arch intermediate tags (`<tag>-amd64` / `<tag>-arm64`) instead of the shared tags when more than one arch is configured
- [x] 2.2 Split the build cache into `buildcache-<image>-<arch>`; keep `ubuntu-latest` for amd64 and `ubuntu-24.04-arm` for arm64
- [x] 2.3 Add a manifest job (runs only for multi-arch) that assembles `latest`, dated, and `sha` tags as multi-arch manifest lists via `podman manifest` and cosign-signs the assembled manifest digest
- [x] 2.4 Preserve the existing direct-tag publish path unchanged for single-arch images
- [x] 2.5 Wire `debian-trixie`, `proxmox-ve`, and `guest` in `.github/workflows/build.yml` with `arches: linux/amd64,linux/arm64` (proxmox-ve keeps its dependency on debian-trixie)
- [x] 2.7 [added during apply] Also publish `dev-scripts` multi-arch (`arches: linux/amd64,linux/arm64`); it is FROM-scratch scripts consumed by the arm64 `m1-macbook` build.
- [x] 2.6 Verify on CI: both arches build, shared tags are manifest lists (`podman manifest inspect ghcr.io/kevindurb/debian-trixie:latest`), and `cosign verify` passes against the shared tag

## 3. Image build validation

- [x] 3.1 Confirm the arm64 `proxmox-ve` build installs the arm64 `proxmox-kernel-7.0.14-*-pve` from the arm64 `pve-no-subscription` index (check build log; no repo or pinning changes expected)
- [x] 3.2 Confirm the arm64 `guest` build completes (no arch-specific packages expected)
- [x] 3.3 Confirm amd64 builds/tags for all three images are byte-for-byte behavior-identical to before (same tags, same signing)
- [x] 3.4 Update image READMEs (`containers/proxmox-ve/README.md`, `containers/guest/README.md`, `README.md` image table/provenance) to note linux/arm64 availability

## 4. Boot-test harness changes

- [x] 4.1 Extend `reusable-boottest.yml` to prefer `tests/boottest/<image>/overlay.<arch>/` over `overlay/` when both exist
- [x] 4.2 Make `tests/boottest/proxmox-ve/verify.sh` discover the slirp NIC (first non-`lo` `en*`/`eth*`) instead of hard-coding `enp0s2`
- [x] 4.3 Add `tests/boottest/proxmox-ve/overlay.arm64/etc/network/interfaces` with the aarch64 virt slirp NIC (confirm the actual name on first CI run; start from `enp0s1`), static address `10.0.2.15/24`, gateway `10.0.2.2` — mirroring `overlay/`
- [x] 4.4 Add arm64 legs (`ha-assist`-style: `arch: arm64`, `runner: ubuntu-24.04-arm`) for `guest` and `proxmox-ve` to `.github/workflows/boottest.yml`
- [x] 4.5 Trigger the boot-test workflow manually and iterate: confirm the guest arm64 leg boots; for `proxmox-ve` arm64, iterate on `-cpu`/TCG fallback if the PVE kernel does not boot on `ubuntu-24.04-arm` / `qemu-virt` (see design.md "Risks")
- [x] 4.6 (not needed — the arm64 PVE leg boots and passes under TCG on ubuntu-24.04-arm; verified 2026-12-30) If the PVE arm64 leg cannot be made green, record the findings in the change's design.md and get maintainer sign-off before demoting it out of the matrix

## 5. Specs and consistency

- [x] 5.1 Run `openspec validate arm64-images` and fix any delta-spec format issues
- [x] 5.2 Check in-flight changes (`guest-image`, `guest-rootless`) for conflicts with the new `boot-testing` and publishing requirements; note any rebase needs in the PR
- [x] 5.3 Confirm the implementation matches the specs: no amd64 behavior change, excluded images (`iso`, `m1-macbook`) untouched
