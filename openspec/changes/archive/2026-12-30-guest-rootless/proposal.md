## Why

The homelab is migrating its guests from root-owned quadlets to rootless quadlets running as an unprivileged `core` user (see the `rootless-quadlets` change in `kevindurb/homelab`). A bootc image cannot be reconfigured at runtime with new packages, so the rootless toolchain and the `core` account itself must exist in the image. This change makes the `guest` image support that model.

## What Changes

- `containers/guest/Containerfile` gains the rootless podman toolchain: `shadow-utils` (`newuidmap`/`newgidmap`), `passt` (pasta networking), `fuse-overlayfs` (fallback storage driver), and confirms `netavark`/`aardvark-dns` presence (podman rootless port mapping + container-name DNS).
- The image creates a `core` user: uid 1000 / gid 1000 (matches the homelab NFS export ownership), locked password, home `/home/core` (or `/var/home/core` per base-image convention), with `/etc/subuid` and `/etc/subgid` ranges for container UID mapping.
- Linger for `core` is enabled in the image build (via `/var/lib/systemd/linger/core`) so user quadlets start at boot without an interactive login.
- Build fails loudly if uid/gid 1000 is ever claimed by another account in the base image, rather than silently remapping.
- No application software, no per-guest identity; the image contract stays "OS + convergence-ready tooling".
- Image is republished (`latest`, dated, `sha`) and consumed by homelab CI and staging provisioning after this merges.

## Capabilities

### New Capabilities

(none — this extends the existing guest image contract)

### Modified Capabilities
- `guest-image`: the image MUST ship the rootless container toolchain and a `core` user (uid 1000) with subuid/subgid mappings and linger enabled; "Required package set" and a new "rootless-ready" requirement capture this. (Delta applies on top of the unarchived `guest-image` change's capability of the same name.)

## Impact

- `containers/guest/Containerfile`, `containers/guest/README.md` (accepted-risk list + rootless notes), image size grows slightly (rootless toolchain only, no apps).
- Downstream: `kevindurb/homelab` `rootless-quadlets` change cannot converge any guest until a `guest` image containing this change is published and referenced; homelab CI's guest-image reference stays `:latest`.
- Bootc base image drift: still floating on `fedora-bootc:44`; the rootless bits are additive and idempotent.
- `.github/workflows/build.yml` unchanged (same `guest` path filter and build job).
