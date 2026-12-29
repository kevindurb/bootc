## Why

The `proxmox-ve` image is built on bootcrew's `ghcr.io/bootcrew/debian-bootc`,
which is Debian unstable (forky), while Proxmox VE 9 ships only for Debian
13 (trixie). The result is a mixed-release system held together by a forced
trixie `perl` pin (`*perl*` → 1001), a frozen `debian:unstable-20261218`
snapshot used to reconstruct the dpkg database the base wipes, and a documented
"sid + trixie skew" accepted risk. bootcrew publishes no trixie variant, so
the mismatch cannot be fixed by waiting for upstream. Building and maintaining
our own Debian trixie bootc base removes the mismatch at the root: one release
end to end, no perl pin, no snapshot reconstruction, and a base we control.

## What Changes

- New `containers/debian-trixie/`: a Debian 13 (trixie) bootc base image,
  vendored from bootcrew's `mono` `debian/` recipe (bootc v1.17.5 built from
  source, dracut `bootc` initramfs, composefs rootfs, ostree 2025.7 built
  from source because trixie ships only 2025.2) with one deliberate
  deviation: `/var/lib/dpkg` is preserved instead of wiped, so `dpkg`/`apt`
  work inside the base and in derived images without any snapshot
  reconstruction. **BREAKING** for consumers of the bootcrew base's
  `/var`-is-empty contract.
- The base is published as `ghcr.io/kevindurb/debian-trixie` (`latest`, dated,
  and `sha` tags, cosign-signed) via a new job in the existing weekly
  `build.yml` workflow; no new CI machinery.
- `containers/proxmox-ve/` is rebased onto the new base: the `dpkg-db`
  reconstruction stage, the `*perl*` → trixie pin, the trixie
  `debian-trixie.sources` + `trixie-perl` preferences, and the
  `--allow-downgrades` flag are all removed. **BREAKING** for the image's
  build inputs; the runtime contract (PVE 9 on the Proxmox kernel, bootc
  upgrade/rollback, ifupdown2 networking) is unchanged.
- README/provenance/verification docs in `containers/proxmox-ve/` are updated
  to match (build command, base digest, removal of the skew risk, honest
  re-verification status).
- The unarchived `proxmox-ve-image` change should be archived before or
  together with this change so the `proxmox-ve-image` spec deltas here apply
  onto it.

## Capabilities

### New Capabilities
- `debian-trixie-base`: a Debian trixie bootc base image built from this
  repository, carrying bootc/composefs, the bootc initramfs, a preserved dpkg
  database, and published to ghcr with weekly rebuilds.

### Modified Capabilities
- `proxmox-ve-image`: the image's build base changes (bootcrew debian-bootc →
  this repo's debian-trixie) and the accepted-risk posture drops the
  sid/trixie skew (the documented trixie/PVE alignment is now native).

## Impact

- New: `containers/debian-trixie/` (Containerfile + vendored build scripts),
  one CI job in `.github/workflows/build.yml`, README for the new image.
- Modified: `containers/proxmox-ve/Containerfile`, `containers/proxmox-ve/README.md`,
  `.github/workflows/build.yml`.
- Registry: new package `ghcr.io/kevindurb/debian-trixie`.
- Boot test: the PVE image must be re-verified in QEMU before the rebase is
  considered done; the base image itself gets a smoke boot.
- Maintenance: we now own a base image. Trixie point releases flow in via the
  weekly rebuild; upstream bootcrew fixes must be ported manually (small
  surface: three scripts + one Containerfile).
