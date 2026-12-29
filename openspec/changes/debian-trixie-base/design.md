## Context

`containers/proxmox-ve` is built on `ghcr.io/bootcrew/debian-bootc` (the
`main` branch recipe in `github.com/bootcrew/mono`): a Debian **unstable**
(forky) image with bootc built from source, a dracut `bootc` initramfs, and a
composefs root. Proxmox VE 9 only publishes packages for Debian 13 (trixie),
so the PVE image layers a trixie repo onto the sid base and pins all `*perl*`
packages to trixie at priority 1001. The base also wipes `/var` (including
`/var/lib/dpkg`), which the PVE image works around by reconstructing the dpkg
database from a frozen `debian:unstable-20261218` snapshot — a second moving
part that must stay in lockstep with the base's own snapshot.

bootcrew publishes no trixie variant (verified against their GHCR tag list:
`latest` and dated sid snapshots only). PVE publishes no forky/sid suite
(verified against download.proxmox.com `dists/`: bullseye, bookworm, trixie).
Debian trixie (13, stable since 2025-08) has `ostree` but no packaged `bootc`
or `composefs`, so bootc must be built from source exactly as upstream does.

This change vendors the trixie equivalent of the bootcrew base into this
repository, publishes it to ghcr, and rebases `containers/proxmox-ve` onto it.

## Goals / Non-Goals

**Goals:**

- A `containers/debian-trixie/` image: Debian 13 (trixie), bootc/composefs,
  same shape and behavior as bootcrew's debian-bootc, so it is a drop-in for
  bootc consumers (currently: the PVE image).
- `dpkg`/`apt` functional inside the base and in derived images without any
  snapshot-reconstruction step.
- Published as `ghcr.io/kevindurb/debian-trixie` (`latest`, dated, `sha` tags),
  cosign-signed, rebuilt weekly by the existing `build.yml`.
- `containers/proxmox-ve` builds on this base with no release-skew workarounds.

**Non-Goals:**

- Contributing the trixie variant upstream to bootcrew (possible follow-up;
  vendoring is deliberately first so this repo is self-contained).
- Changing bootc's version policy: build the same v1.17.5 as upstream, bump
  deliberately, not automatically.
- Debian forky/sid consumers, or keeping the trixie image minimal to the PVE
  use case (it stays a general-purpose base like upstream's).
- Migrating off the `bootc install` flow or changing PVE packaging itself.

## Decisions

### D1. Vendor the bootcrew recipe, don't fork or depend on upstream at runtime

Copy and adapt `mono/debian/Containerfile` + `mono/shared/{build.sh,
initramfs.sh, bootc-rootfs.sh}` into `containers/debian-trixie/`. Alternatives
considered: (a) a git fork of bootcrew/mono with a trixie flavor — closer to
upstream but drags in their CI conventions and a second repo to keep green;
(b) wait for/consume an upstream trixie image — doesn't exist and we don't
control its cadence. Vendoring keeps one repo, one CI, and ~150 lines of
adapted shell/Containerfile to maintain. Upstream drift is expected to be
small; we port deliberately.

Base is `docker.io/library/debian:trixie` (floating stable tag — point releases
are security updates we *want* on the weekly rebuild; the published dated tags
preserve reproducibility after the fact).

### D2. Build bootc v1.17.5 from source, not from Debian packages

Trixie has `ostree` but no `bootc`/`composefs` packages (checked
`dists/trixie/main/binary-amd64/Packages.gz`). Upstream's build path
(`build.sh`: cargo build of bootc-dev/bootc, `install-all` into a scratch
prefix, copied into the final stage) is reused unchanged, including the
`BOOTC_VERSION` pin. The Rust toolchain is fetched in a throwaway builder
stage, so the final image carries no toolchain.

**Amendment (from implementation):** bootc v1.17.5's vendored
`crates/ostree-ext` enables the `v2025_3` feature on the `ostree` crate, so a
build against trixie's `libostree-1-dev` (2025.2-1, confirmed via
`Packages.gz`; no trixie-backports/security candidate) fails at
`pkg-config ostree-1 >= 2025.3`. Rather than carry a trixie↔unstable ostree
mix (the exact class of skew this change exists to eliminate) nor patch
bootc's gated soft-reboot calls (`deployment_can_soft_reboot` et al.), we
build ostree 2025.7 from the upstream release tarball
(`libostree-2025.7.tar.xz`, sha256-pinned, autotools, no soup/curl/introspection).
**Amendment 2:** trixie has no composefs packages at all, and ostree's composefs
support is required at `bootc install` time ("composefs: enabled at runtime,
but support is not compiled in" without it), so libcomposefs 1.0.8 is also
built from source (`composefs-1.0.8.tar.xz`, sha256-pinned, meson). Both link
into `/ostree-root/usr` and land in the final image; the distro's
`ostree`/`libostree-dev` are not installed.

### D3a. Composefs backend, not ostree backend

`bootc install` supports two backends. The image installs the composefs
backend: `/usr/lib/composefs/setup-root-conf.toml` (empty = upstream
defaults) marks it composefs-native, and `/usr/lib/ostree/prepare-root.conf`
(inherited from upstream's rootfs script) was removed because its presence
forces the legacy ostree backend, where systemd-boot is unsupported. The
composefs path mounts `/` as erofs+composefs with `verity=require` and a
persistent ext4 `/var` — verified end-to-end on aarch64 (install, boot,
`systemctl is-system-running` → `running`). The composefs backend has no
bootupd requirement for systemd-boot; bootupd (v0.4.1, source build) is still
in the image for the ostree/grub fallback path and for Fedora-parity.

### D3. Preserve `/var/lib/dpkg` in the base (the one deliberate deviation)

Upstream `bootc-rootfs.sh` does `rm -rf /var`, which is why the PVE image
needs its dpkg-database reconstruction hack. The vendored script instead
removes `/var` contents **except `/var/lib/dpkg`** (and keeps/recreates the
small supporting dirs: `/var/lib/apt/lists/partial`,
`/var/cache/apt/archives/partial`, `/var/log/apt`). Rationale:

- The dpkg database is exactly the metadata the base already embodies;
  shipping it is ~10–20 MB of text and makes the base and every derived image
  self-describing (`dpkg -l`, `apt policy` work out of the box).
- It deletes the frozen-snapshot reconstruction from the PVE image and the
  entire class of "base moved, snapshot didn't" failures.
- Cost: bootc may warn about image-shipped `/var` content (same class of
  benign lint note the PVE image already tolerates); dpkg metadata in `/var`
  is not managed by bootc updates, which is correct — package operations are
  an image-rebuild concern in this model.

`bootc-rootfs.sh`'s other behaviors (symlinks for `/home`, `/srv`, `/opt`,
`/mnt`, `/usr/local`, `root`; tmpfiles entries; `/ostree` symlink;
the `/usr/lib/composefs/setup-root-conf.toml` marker selecting the bootc
composefs backend (empty file = upstream defaults); the ostree
`prepare-root.conf` is deliberately absent) are preserved as-is.

### D4. Distribution via the existing GHCR pipeline, not a new one

One new job in `.github/workflows/build.yml` calling `reusable-build.yml` with
`image: debian-trixie`. Inherits: `latest`/dated/`sha` tags, cosign signing
with the existing key, weekly Sunday rebuild plus on-push builds, arm64 not
enabled (amd64 only — matches the PVE target; adding arm64 is a one-line
`arch:` change later). Image name `ghcr.io/kevindurb/debian-trixie`.

### D5. Rebase `containers/proxmox-ve` in the same change

FROM ghcr.io/kevindurb/debian-trixie:latest. Dropped from the Containerfile:
the `dpkg-db` stage and its `debian:unstable-20261218` + snapshot pins, the
`debian-trixie.sources`, the `trixie-perl` preferences, the `*perl*` pin
comment block, the `--allow-downgrades` flag, and the stale `-35-pve` comment.
`apt-get update` then resolves entirely within trixie + pve-no-subscription +
tailscale (unchanged). The trixie perl pin disappears because the base *is*
trixie. Boot test must be re-run; the Tailscale rebuild that was never
boot-tested gets verified for free as part of this.

### D6. Change relationships

The `proxmox-ve-image` change (complete, unarchived) owns the spec for the PVE
image. This change adds a delta on that capability (build base + accepted
risks). Archive `proxmox-ve-image` first (or together) so the delta applies
cleanly; noted in tasks.md.

## Risks / Trade-offs

- **We now maintain a base image.** → The weekly rebuild surfaces bitrot;
  the recipe is ~150 vendored lines with no fork CI to appease. Accepted
  deliberately — it is the price of killing the sid/trixie skew.
- **ostree is a source build, not a distro package**: two things to keep honest — (a) the `OSTREE_VERSION`/sha256 pins in the Containerfile, and (b) whenever the `ostree` ABI or deb arrives in trixie at ≥ 2025.3 (or a trixie-backport), switch back to the distro package. → Bump deliberately on upstream releases, not automatically; noted in the image README.
- **bootc built from source on every build** (~minutes, needs network for
  crates.io + GitHub). → Same trade upstream makes; pinned `BOOTC_VERSION` and
  cargo lockfile keep it reproducible.
- **Base image is larger / carries dpkg metadata** → a few MB; buys removal of
  an entire reconstruction stage.
- **Upstream drift**: bootcrew may fix bugs we don't get automatically. →
  Watch `bootcrew/mono` releases; port deliberately; the vendored files carry
  provenance headers naming the upstream commit.
- **No arm64 yet** → amd64-only matches the single amd64 build job convention;
  extending later is mechanical.
- **Archive ordering with `proxmox-ve-image`** → if this change archives first,
  the MODIFIED deltas have no base requirements to modify. Mitigation: archive
  order documented in tasks.md.

## Migration Plan

1. Add `containers/debian-trixie/`; stub-test locally with podman (build,
   `bootc container lint`, `dpkg -l` inside the image, apt works).
2. Wire the `debian-trixie` job into `build.yml`; first CI build publishes
   `ghcr.io/kevindurb/debian-trixie`.
3. Smoke-boot the base in QEMU (same recipe as the PVE README) before anyone
   consumes it.
4. Rebase `containers/proxmox-ve` (D5); rebuild; full QEMU verification
   (PVE boot, web UI, ZFS, Tailscale unit enabled); update README provenance.
5. Rollback story is unchanged for PVE consumers (`bootc rollback`). For the
   repo itself: revert the rebase commit; the bootcrew base remains published
   and pullable, so rolling back the PVE image change reverts the base too.

## Open Questions

- Publish the base as a public package on ghcr (current assumption: yes,
  matching the other public images from this repo) — confirm at archive time.
- Whether to add an arm64 build job later (amd64 only for now).
