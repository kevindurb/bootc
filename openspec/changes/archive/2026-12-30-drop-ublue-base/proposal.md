## Why

The kinoite image family builds on `ghcr.io/ublue-os/kinoite-main`, an
intermediate Universal Blue image that ublue has announced it is trimming
support for (December 2026: `base-main` retired, intermediate images
deprioritized in favor of Aurora/Bazzite/Bluefin; `kinoite-main` is now built
on the Fedora Remix preview with a 4-week tag expiry). The same images flag
apply by transitivity to `akmods` / `akmods-nvidia-lts`, which `macbook` and
`htpc` consume. The Fedora project publishes and daily-builds the same
Kinoite payload directly (`quay.io/fedora/fedora-kinoite`, identical
`ostree.final-diffid` lineage as the current ublue image), so depending on
Fedora directly removes the middle dependency without changing the base
content.

## What Changes

- `containers/kinoite`: base swap `ghcr.io/ublue-os/kinoite-main:44` →
  `quay.io/fedora/fedora-kinoite:44`. Re-create the ublue deltas this repo
  relies on that stock Fedora lacks: negativo17 `fedora-multimedia` repo with
  mesa override + versionlock, flathub remote (replacing Fedora's flatpak
  remote), staged automatic updates (`rpm-ostreed-automatic` + flatpak update
  timers), qt6 versionlock, CJK fontconfig symlink, `fedora-repos-archive`.
- `containers/macbook`: build the Broadcom `wl` kmod from RPM Fusion akmod
  source at image build time (kernel-devel against the image's kernel),
  replacing `COPY --from=ghcr.io/ublue-os/akmods:main-44`.
- `containers/htpc`: drop `akmods-nvidia-lts` and ublue's `nvidia-install.sh`
  entirely. Install the NVIDIA 580 LTS userspace from negativo17's
  `fedora-nvidia-580` repo (the same source ublue's akmods uses) and build
  the `nvidia.ko` kmod at image build time via akmods against the image's
  kernel. Remove the kernel-erase/install dance and the ublue kernel
  versionlock. Keep the mesa 32-bit sync from `fedora-multimedia` and the
  dracut `force_drivers` nvidia configuration.
- No references to `ghcr.io/ublue-os/*` remain in the kinoite family.
  **BREAKING**: built images no longer carry ublue policy/signing bits or the
  ublue kernel versionlock; kmods are built at image build time and are
  unsigned (Secure Boot must stay disabled); images rebase cleanly but a
  same-window rollback to a pre-change deployment is unaffected.
- `steamdeck` (bazzite) and `m1-macbook` (Asahi) are out of scope and keep
  their current bases.
- Public images will carry Fedora trademarks again (unavoidable: the Fedora
  Remix base ublue adopted does not allow anonymous pulls, so it cannot be
  used from CI).

## Capabilities

### New Capabilities
- `kinoite-base`: requirements for the Fedora-Kinoite-derived image family —
  base identity, the repos/packages layered on top, out-of-tree kernel module
  builds for nvidia and Broadcom `wl`, and automatic update behavior.

### Modified Capabilities

None. `boot-testing` already requires the kinoite-family images to boot in
CI; that requirement is unchanged.

## Impact

- `containers/kinoite/Containerfile`, `containers/macbook/Containerfile`,
  `containers/htpc/Containerfile`, new kmod build script(s) under those dirs,
  README base-image table.
- CI: image builds get longer (nvidia/wl kmod compile); boot tests unchanged
  in scope. No new secrets or registries required.
- Runtime behavior: updates become staged/automatic (as under ublue);
  kernel follows Fedora with each rebuild; kmod/kernel mismatch window
  eliminated by building against the image's exact kernel NVR.
