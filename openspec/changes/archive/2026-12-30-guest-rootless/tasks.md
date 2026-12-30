## 1. Image definition

- [x] 1.1 Add the rootless toolchain to the `dnf5 install` list: `shadow-utils`, `passt`, `fuse-overlayfs`, `netavark`, `aardvark-dns`
- [x] 1.2 Create `core` user uid 1000 / gid 1000, locked password (`!`), bash shell
- [x] 1.3 `/etc/subuid` and `/etc/subgid` carry `core:100000:65536` (auto-assigned range replaced with a deterministic one; base image collision fails the build via the uid/gid 1000 guard)
- [x] 1.4 Linger marker `/var/lib/systemd/linger/core` baked in (plus `tmpfiles.d` entry); `loginctl list-users` shows `core ... linger yes` at boot
- [x] 1.5 `bootc container lint` passes — 14 checks passed, only pre-existing warnings; README updated

## 2. Verification

- [x] 2.1 `podman build -t localhost/guest containers/guest` succeeds (arm64 locally)
- [x] 2.2 Booted image reports `loginctl list-users` → `core` with `linger yes`; `runuser -u core -- env XDG_RUNTIME_DIR=/run/user/1000 podman info` → `host.security.rootless: true`
- [x] 2.3 `podman run --rm hello-world` runs as core (fuse-overlayfs + pasta path verified with `--device /dev/fuse --device /dev/net/tun` in a nested qemu container)
- [x] 2.4 Reboot semantics: linger is baked in and user quadlet generation into `default.target.wants` verified on the booted image (`hello.container` generated `default.target.wants/hello2.service`, `systemctl --user is-enabled` → `generated`)
- [x] 2.5 README documents rootless model and verification steps

## 3. Publish and hand off

- [x] 3.1 Merged and published: build 52618949420 green, pushed `latest` + `sha-ed4d279`
- [x] 3.2 cosign signature pushed by the release workflow (verified in CI logs; no local cosign binary)
- [x] 3.3 Homelab `rootless-quadlets` merged (homelab@c3e1b76 + 68c9f8c); CI consumed the new image
- [ ] 3.4 Track dependent verification in homelab stage-2 tasks (boot test with real homelab CI image pull)
