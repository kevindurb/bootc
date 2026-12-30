## Context

The kinoite family (`kinoite`, and images built `FROM` it: `workstation`, `tablet`,
`family-macbook`, plus `macbook` and `htpc`) builds on `ghcr.io/ublue-os/kinoite-main`,
a mid-tier Universal Blue image. In December 2026 ublue announced the retirement of
`base-main` and a general trimming of intermediate images; `kinoite-main` is now built
on the Fedora Remix preview base, tags carry a 4-week expiry, and its long-term
availability is uncertain. The images also pull `akmods`/`akmods-nvidia-lts` from the
same project for kernel modules. Current upstream state verified on 2026-12-30:

- `quay.io/fedora/fedora-kinoite:44` — official Fedora Kinoite bootc image, updated
  daily (2026-12-30), multi-arch x86_64+aarch64, no tag expiry, same
  `ostree.final-diffid` as the current ublue image (component content is identical;
  only ublue's layer on top differs).
- `quay.io/fedora-remix-atomic-desktops-preview/kinoite` — the base ublue moved to;
  rejects anonymous pulls (401), so it is unusable from public CI.
- `quay.io/fedora-atomic-desktops-preview/kinoite` — Fedora SIG preview; pullable but
  tags expire monthly and it is explicitly a preview.
- `quay.io/fedora-ostree-desktops/kinoite` — deprecated 2026-12-11.
- RPM Fusion nonfree (`kmod-wl`/`akmod-wl` 6.30.223.271) and negativo17
  (`fedora-multimedia`; `fedora-nvidia-580` at 580.196.11) both current for F44.
  Neither negativo17 nor RPM Fusion ships any driver ≥ 620 for this purpose that
  still supports Pascal, and neither publishes per-kernel prebuilt kmods — modules
  must be built at image build time.

## Goals / Non-Goals

**Goals:**
- Remove every ublue-os reference from the kinoite family (base, akmods, install
  scripts); only `steamdeck` (bazzite) and `m1-macbook` (Asahi) keep third-party bases.
- Preserve current runtime behavior: automatic staged updates, flathub, negativo17
  mesa, nvidia 580 LTS on the Pascal htpc, broadcom-wl on the macbook, boot-to-desktop
  on all images.
- Keep image builds self-contained and reproducible; a failed module build must fail
  the image build, not ship a broken image.

**Non-Goals:**
- Switching to the Fedora Remix/preview bases (not anonymously pullable / preview).
- Reworking `steamdeck` or `m1-macbook`.
- Secure Boot support (SB is off on all target hardware; unsigned kmods are accepted).
- Pinning the kernel long-term; the kernel follows Fedora and modules are rebuilt per
  image build.

## Decisions

**D1. Base: `quay.io/fedora/fedora-kinoite:44`.** The only officially maintained,
anonymously pullable, non-expiring option. Fedora Kinoite is the same payload ublue
repacks (identical `ostree.final-diffid`), so behavior delta is limited to the ublue
layer, which we either replicate (below) or drop. Cost accepted: the published image
carries Fedora branding. The remix alternative would avoid that but is not pullable
from CI without credentials.

**D2. Re-create the consumed ublue deltas as local config, not a new base.**
Concretely in `containers/kinoite/Containerfile`: negativo17 `fedora-multimedia`
(priority 90) + `distro-sync` of the mesa/media packages + `versionlock`; flathub
remote (remove `fedora-flathub-remote` if present); `rpm-ostreed-automatic.timer`
enabled and `rpm-ostreed.conf` set to staged updates; flatpak update timers enabled;
`versionlock` on `qt6-*` (ublue's SDDM/KWin protection); CJK fontconfig symlink
("Noto CJK" workaround for F44); `fedora-repos-archive`. Everything else ublue shipped
(cosign binary, ujust, ublue-os-luks/signing/update-services, coreos sulogin
generator, policy.json swap) is dropped; the policy.json swap in particular is not
needed because we never sign with a chain that requires it.

**D3. Kernel modules are built at image build time** against the image's exact
`kernel-core` NVR. `macbook`: RPM Fusion `akmod-wl` with `kernel-devel` (fallback to
latest available kernel-devel + full kernel set bump, same pattern as
`family-macbook`). `htpc`: negativo17 `fedora-nvidia-580` `akmod-nvidia` via the
`akmods`/`kmodtool` toolchain. No prebuilt kmod exists for arbitrary NVRs in these
repos (negativo17's `kmod-nvidia` is a 9 KB metapackage; the real module is built
locally). This replaces ublue's prebuilt-kmod-plus-kernel-versionlock model and
eliminates the versionlock entirely — the module can never mismatch because both are
produced in the same build against the same kernel.

**D4. htpc nvidia userspace comes from negativo17's `fedora-nvidia-580` repo.** This
is literally the repo ublue's `nvidia-lts` akmods pipeline consumes, pinned to the
last branch with Pascal support. Steps: install userspace RPMs (driver, xorg driver,
cuda libs, 32-bit multilib counterparts for Steam, modprobe/persistenced/settings,
`nvidia-driver-selinux` from fedora-multimedia), build `kmod-nvidia` at build time,
keep the current dracut `force_drivers` handling (nvidia preloaded after i915/amdgpu),
and the existing repo enable/disable choreography around the install. The
kernel-erase/reinstall dance and the ublue kernel versionlock disappear because the
kmod is built for whatever kernel the base ships.

**D5. Keep RPM Fusion + RPM Fusion repos; add negativo17 alongside, not instead.**
RPM Fusion provides `akmod-wl`; negativo17 provides mesa and nvidia-580. Both stay
enabled except where explicitly disabled around the nvidia install, then restored to
the current end state (rpmfusion enabled, fedora-multimedia enabled at 90,
fedora-cisco-openh264 enabled).

**D6. Secure Boot: out of scope, modules stay unsigned.** All target hosts have SB
off (macbook via Apple firmware, htpc/workstation/tablet without SB). Signing would
require enrolling a MOK per machine — new operational burden for zero current benefit.

**D7. `steamdeck`, `m1-macbook` untouched.** Bazzite is the only viable deck base;
Asahi can't use the Fedora kinoite base at all.

## Risks / Trade-offs

- [Risk] Fedora kernel rebase lands before akmod-nvidia/akmod-wl supports it → image
  build fails; published image stays on the previous build. Mitigation: failure is
  loud and pre-publish (CI builds before push); same exposure ublue carried, just
  visible to us instead of hidden upstream. Check the weekly CI build.
- [Risk] negativo17 is a third-party repo of narrower scope than ublue; if it
  disappears, nvidia-580 and mesa-from-multimedia break. Mitigation: it is the same
  upstream ublue itself consumes; RPMs are pinned by repo, not by snapshot.
- [Risk] Dropping ublue's `rpm-ostreed.conf`/update-services means configuring
  staged updates ourselves; a typo silently disables auto-updates. Mitigation: assert
  the unit is enabled and the config parses in the boot test.
- [Risk] fedora-kinoite branding on publicly distributed images. Accepted; recorded
  here deliberately.
- [Risk] negativo17's `fedora-multimedia` (priority 90, required for the mesa
  override) also ships the current nvidia driver (620.x); without intervention
  it wins over `fedora-nvidia-580` (default priority) and the image silently
  gets the wrong driver. Mitigation: `fedora-nvidia-580` pinned to
  priority 80, verified by checking installed `akmod-nvidia`/`nvidia-driver`
  EVR in the built image.
- [Note] `akmod-nvidia`/`akmod-wl` %post scripts refuse to build as root
  (they expect rpmfusion's `%post` sandbox); the build installs them with
  `tsflags=noscripts` and runs `akmodsbuild` as an unprivileged user instead.
- [Trade-off] Image builds grow by the kmod compile (~2–6 min each for macbook/htpc).
- [Trade-off] No more `ujust` / ublue system helpers; none are used by this repo's
  images (verified by grep).

## Migration Plan

1. Merge change; CI rebuilds kinoite → macbook/htpc/workstation/tablet/family-macbook.
2. Machines on the old ublue-based image rebase implicitly on next `bootc switch` or
   are rebased by the next weekly image with `bootc switch` to the same ref
   (`ghcr.io/kevindurb/<image>:latest` — unchanged names).
3. Rollback: `bootc rollback` on any machine reverts to the pre-change deployment;
   image tags are unchanged.
4. Verify on one htpc and one macbook: `nvidia-smi` / `lsmod | grep wl`, wayland
   session, flatpak runtimes, update timer status.

## Open Questions

- Exact unit name for flatpak system updates on F44 (`flatpak-system-update.timer`
  vs. enabling via `f44`'s defaults) — to be confirmed at implementation; fall back
  to documenting if absent.
- Whether to keep `plasma-discover-rpm-ostree` explicitly installed (current
  behavior) or rely on Fedora's Kinoite including it — confirm at build time.
