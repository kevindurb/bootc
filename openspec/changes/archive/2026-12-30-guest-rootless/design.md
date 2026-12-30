## Context

The `guest` image (`quay.io/fedora/fedora-bootc:44` + a thin layer) is the boot base for every homelab service VM. Today it ships `openssh-server`, `cloud-init`, `podman`, `tailscale`, `qemu-guest-agent`, `chrony` — nothing for rootless containers beyond what podman pulls transitively, and no unprivileged user. The `homelab/rootless-quadlets` change requires guests where `core` (uid 1000, matching the NFS export ownership) can run rootless podman quadlets that start at boot without login. Bootc images cannot be augmented at runtime with new packages, so the toolchain and the account must land here.

## Goals / Non-Goals

**Goals:**
- `core` user (uid/gid 1000) baked into the image with locked password, sane home, subuid/subgid ranges.
- Rootless podman path fully functional: `podman info` as `core` reports working graphroot, network backend, and DNS.
- Linger enabled via image build (file in `/var/lib/systemd/linger/`), so user units start at boot.
- Fail-fast build: uid/gid 1000 collision in the base image aborts the build, not the fleet.

**Non-Goals:**
- No per-guest identity, secrets, or keys (cloud-init still owns identity).
- No application packages (unchanged policy).
- No change to the root path (root quadlets keep working; the image must not break existing consumers mid-transition).
- No SELinux policy changes.

## Decisions

1. **`core` uid/gid 1000, locked password, `/home/core`.** Matches Fedora CoreOS convention (same uid the NFS export already uses) and the homelab's uid-1000 data model. Locked password + no authorized_keys: SSH access stays root/key via cloud-init seed exactly as today; `core` exists to own workloads, not to log in. Shell is set to a plain login shell (needed for `machinectl`/`su -` style management if ever required) but password stays locked.

2. **Explicit `/etc/subuid` and `/etc/subgid` entries** (`core:100000:65536`), written verbatim in the Containerfile, not delegated to `useradd` heuristics — deterministic across base-image drift, and build fails if the files contain an unexpected `core` entry.

3. **Toolchain packages**: `shadow-utils` (newuidmap/newgidmap — setuid helpers podman calls to set up the userns), `passt` (pasta, the default unprivileged networking backend for podman ≥ 5), `fuse-overlayfs` (fallback when native overlay in userns is unavailable), and verify `netavark` + `aardvark-dns` (rootless network + container-name DNS) — present as podman deps on fedora-bootc today, but task pins them explicitly so a base-image change surfaces in CI rather than at converge time.

4. **Linger via `/var/lib/systemd/linger/core`** (empty marker file) created at build time; `loginctl enable-linger` needs a running systemd, which a container build does not have. This file is exactly what loginctl creates.

5. **Fail-fast on uid 1000 collision**: the Containerfile asserts `! getent passwd 1000` (and gid 1000) before creating the user. If FCOS-derived or future base images ship a `core`-like account, the build breaks loudly instead of shadowing it.

6. **No linger for root, no user quadlet units baked** — the image carries mechanism, not policy; homelab Ansible renders units.

## Risks / Trade-offs

- [Base image changes (packages removed/renamed in Fedora 44+)] → CI build fails on `dnf5` transaction; acceptable, caught pre-merge.
- [`podman info` differs between rootful and rootless (e.g. network backend)] → verification in CI/QEMU boot, not container build; noted as a follow-up verification task.
- [subuid ranges could collide with a future multi-user image] → single fixed range now; revisit only if a second user is ever added (not planned).
- [Overlay-on-userns support regresses on older kernels] → `fuse-overlayfs` installed as fallback; homelab guests run current Fedora kernels where native overlay works.

## Migration Plan

1. Merge this change → CI publishes `guest:latest` (dated + sha tags).
2. homelab CI picks up `:latest` on next run; verify the guest-ci quadlet checks pass (after homelab `rootless-quadlets` is merged).
3. Staging (stage-2) guests provision from the new image; production cutover unchanged (still a fresh converge).
4. Rollback: revert the Containerfile; republish previous image digest; homelab converge works as before (rootful quadlets unchanged by this image — additive packages and one new user).

## Open Questions

- Whether to also bake `sssd`/`sudo` rules for a possible future `core` SSH path — deliberately out of scope; `core` stays non-login.
- Whether homelab CI's guest container allows nested unprivileged userns creation on GitHub-hosted runners — tracked in homelab tasks.md 4.4, does not affect this image's contents.
