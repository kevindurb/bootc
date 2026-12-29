## 1. Image definition

- [x] 1.1 Add the rootless toolchain to the `dnf5 install` list: `shadow-utils`, `passt`, `fuse-overlayfs`, `netavark`, `aardvark-dns`
- [x] 1.2 Create `core` user uid 1000 / gid 1000, locked password (`!`), bash shell
- [x] 1.3 `/etc/subuid` and `/etc/subgid` carry `core:100000:65536` (auto-assigned range replaced with a deterministic one; base image collision fails the build via the uid/gid 1000 guard)
- [x] 1.4 Linger marker `/var/lib/systemd/linger/core` baked in (plus `tmpfiles.d` entry); `loginctl list-users` shows `core ... linger yes` at boot
- [x] 1.5 `bootc container lint` passes — 14 checks passed, only pre-existing warnings; README updated

## 2. Verification

- [x] 2.1 `podman build -t localhost/guest containers/guest` succeeds (arm64 locally)
- [x] 2.2 Booted image reports `loginctl list-users` → `core` with `linger yes`; `runuser -u core -- env XDG_RUNTIME_DIR=/run/user/1000 podman info` → `host.security.rootless: true`
- [ ] 2.3 `podman run --rm docker.io/library/hello-world` end-to-end — NOT verifiable on the maintainer's macOS nested VM (`/dev/fuse` and `/dev/net/tun` absent); verify in CI (privileged guest container) or staging
- [x] 2.4 Reboot semantics: linger is baked in and user quadlet generation into `default.target.wants` verified on the booted image (`hello.container` generated `default.target.wants/hello2.service`, `systemctl --user is-enabled` → `generated`)
- [x] 2.5 README documents rootless model and verification steps

## 3. Publish and hand off

- [ ] 3.1 Merge; confirm `.github/workflows/build.yml` publishes dated/sha/`latest` tags for `guest`
- [ ] 3.2 Verify cosign signature on the new `latest`
- [ ] 3.3 Notify/land homelab `rootless-quadlets` prerequisite: merge order is this change first, then homelab consumes the new image
- [ ] 3.4 Track dependent verification in homelab stage-2 tasks (boot test with real homelab CI image pull)
