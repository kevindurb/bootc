## Context

Proxmox shipped official arm64 builds of Proxmox VE (9.2+, 2026-08), validated
on NVIDIA Grace/Vera. The use case here is Apple Silicon: run the same
hypervisor and guests under QEMU on aarch64 Macs instead of maintaining a
separate x86-only fleet.

Facts verified on 2026-12-30:

- `pve-no-subscription` trixie publishes `binary-arm64`: `proxmox-ve` 9.3.0,
  `proxmox-kernel-7.0.14-36-pve` (amd64 is at -37; arm64 trails by one
  revision), `zfsutils-linux` 2.4.4-pve1 (parity with amd64), `qemu-server`,
  `pve-qemu-kvm`, `pve-container`, `pve-manager`. Repo metadata lists
  `Architectures: amd64 arm64`.
- `debian:trixie` is multi-arch, but has **no** `linux-image-generic` on
  arm64; the generic arm64 metapackage is `linux-image-arm64`.
- `fedora/bootc:44` (guest base) is already consumed as arm64 by `ha-assist`,
  which also proves the `ubuntu-24.04-arm` + `qemu-system-aarch64` + AAVMF
  boot-test path in CI.
- Neither `qemu-system-aarch64` nor the PVE arm64 kernel's hardware support
  had been verified against `-machine virt` at the time of writing; resolved
  in implementation (boots fine under TCG — see Open Questions).

Current state: every image in this repo publishes amd64 only. Each image job
in `reusable-build.yml` pushes its tags to the shared tag directly, which
cannot survive a second architecture pushing the same tag.

## Goals / Non-Goals

**Goals**
- `debian-trixie`, `proxmox-ve`, `guest` publish as multi-arch manifest lists
  (`latest`, dated, `sha`) with shared tags; amd64 consumers unchanged.
- arm64 builds run natively (no QEMU-emulated builds).
- arm64 boot tests for `guest` and `proxmox-ve` in the weekly matrix.
- CI publishing mechanics reusable for future multi-arch images.

**Non-Goals**
- The `iso/` installer path (stays amd64; arm64 install media is a separate
  change).
- Asahi/`m1-macbook`, `ha-assist`, other images — untouched.
- Image contents, runtime behavior, PVE configuration — no changes.
- macOS-local build/run documentation beyond noting the QEMU caveat.
- Making `guest-image`'s in-flight spec cover arm64 (it explicitly deferred
  ARM; this change replaces that deferral via the shared capabilities).

## Decisions

### 1. Publish manifest lists on the shared tags; arch-suffixed intermediates
Per-arch jobs push `<tag>-amd64` / `<tag>-arm64` (including
`latest-arm64`, `<sha>-arm64`); a trailing manifest job combines them into
the shared tags with `podman manifest`. Alternatives considered:

- *Race the shared tag from two jobs (current behavior × 2)* — rejected: last
  writer wins, amd64 gets clobbered intermittently.
- *`docker buildx imagetools` from CI* — adds a Docker dependency to a
  podman/buildah workflow for no benefit; `podman manifest` is already on the
  runners.
- *Separate `-arm64` tags only, no manifest* — makes `latest` silently
  arch-limited; rejected in favor of true multi-arch.

Single-arch images keep the current direct-push path; the manifest job runs
only when `arches` lists more than one architecture.

### 2. Native runners, per-arch caches
`linux/amd64` → `ubuntu-latest`, `linux/arm64` → `ubuntu-24.04-arm` (the same
label the `ha-assist`/`m1-macbook` jobs use). `buildcache-<image>` splits into
`buildcache-<image>-<arch>`; a shared cache tag across architectures mixes
layers that can never be reused and poisons `--cache-to`.

### 3. `debian-trixie` gains an arm64 build, `linux-image-generic` becomes arch-conditional
The only amd64-specific package in the base is `linux-image-generic`
(→ `linux-image-arm64`). Everything else (ostree/composefs/bootupd from
source, `dpkg-architecture`-derived multiarch paths, systemd-boot-efi) is
arch-agnostic. The arm64 base is a prerequisite for the arm64 PVE build and
gets the same lint gate and tags.

### 4. PVE arm64 consumes the same trixie `pve-no-subscription` repo
The repo publishes arm64; `apt` resolves it natively. No new repo, key, or
pinning. Kernel will be `proxmox-kernel-7.0.14-36-pve` (arm64 trails amd64 by
one revision — expected, transient, and self-healing as Proxmox publishes).
Kernel purge/`pve-firmware`/ZFS logic in the Containerfile is
architecture-agnostic as written.

### 5. Boot-test the PVE arm64 leg now, accept it may fail
The maintainer explicitly wants both arm64 legs in CI immediately rather than
after a manual spike. The leg reuses the `ha-assist` pattern:
`ubuntu-24.04-arm`, `qemu-system-aarch64 -machine virt`, KVM if available
else TCG. If the PVE arm64 kernel does not boot under `virt`, the fix is
`-cpu max` under TCG or, worst case, documenting the leg as non-viable and
demoting it — decided with boot logs in hand, not up front. Risk is
contained to the leg itself; nothing else depends on it.

### 6. Arch-specific overlays for slirp fixtures
The PVE leg's overlay hard-codes `enp0s2` (q35 slirp NIC). The aarch64 virt
machine names the NIC differently (expected `enp0s1`; confirm in CI).
`reusable-boottest.yml` will prefer `tests/boottest/<image>/overlay.<arch>/`
over `overlay/`; `verify.sh` will probe the NIC (`ls /sys/class/net`, first
`en*`/`eth*` other than `lo`) instead of asserting `enp0s2`.

### 7. amd64 behavior is frozen
Existing x86_64 legs, tags, cosign flow, and publish cadence are unchanged;
multi-arch only adds the arm64 leg and the manifest indirection for the three
converted images.

## Risks / Trade-offs

- **PVE arm64 kernel under `qemu-virt`** — verified bootable under TCG on
  `ubuntu-24.04-arm` (2026-12-30, `boottest` run 52777754352: leg green,
  including the `verify.sh` PVE checks). The concern remains for KVM hosts
  with armv8-only silicon, but the CI gate passes as written.
- **Manifest mis-assembly breaks all consumers** → manifest job fails closed:
  it runs only after both per-arch pushes succeed, and it re-signs the
  assembled manifest list; a failed manifest step leaves the previous
  (working) `latest` in place.
- **PVE arm64 package lag vs amd64** (currently one kernel revision) → builds
  resolve whatever arm64 has at build time; the single-`/usr/lib/modules`-tree
  check in the Containerfile already enforces consistency.
- **Weekly arm64 base rebuild doubles base build cost** → accepted; builds
  are cached and run in parallel.
- **cosign verification of manifest lists** — consumers verifying with
  `cosign verify ghcr.io/kevindurb/guest:latest` get the manifest-list
  signature; that is the standard behavior and matches GitHub-native flows.
- **Overlay/NIC-name drift between local runs and CI** → arch-specific
  overlay naming keeps both paths explicit rather than guessed.

## Migration Plan

1. Land workflow changes + `debian-trixie` arch-conditional package; verify
   both arch builds in CI; confirm shared `latest` manifest lists for the base.
2. Land `proxmox-ve` + `guest` arm64 jobs; verify manifest lists resolve
   correctly with `podman manifest inspect` for both platforms.
3. Add arm64 boot-test legs (`guest`, `proxmox-ve`); iterate on the PVE leg
   until green or explicitly descoped with maintainer sign-off.
4. Rollback: revert the workflow/overlay commits; the last amd64-only
   `latest` tag remains valid because shared tags are only re-pointed by a
   successful manifest job. Consumers on amd64 see no behavior change at any
   point.

## Open Questions

- ~~Does the PVE arm64 kernel boot under `qemu-virt`?~~ Yes — first CI run
  (2026-12-30) passed under TCG on `ubuntu-24.04-arm` with `-cpu max`; KVM
  was unavailable (`/dev/kvm` absent) and is not required.
- ~~NIC name for aarch64 virt slirp~~ `enp0s1`, confirmed by the first CI run;
  the arm64 overlay and `verify.sh` both rely on it (verify.sh discovers the
  NIC generically, the overlay hard-codes `enp0s1`).
- The arm64 legs depend on TCG patience (guest reaches SSH in ~7–10 minutes);
  if runner hardware ever gains KVM for arm64, legs get faster with no changes.
- Whether the arm64 `guest` leg should gate merges immediately or soak for a
  week before becoming a required check (maintainer's call at PR time).
