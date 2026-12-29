## 1. Image definition

- [ ] 1.1 Add `shadow-utils`, `passt`, `fuse-overlayfs`, `netavark`, `aardvark-dns` to the `dnf5 install` list in `containers/guest/Containerfile`
- [ ] 1.2 Create `core` user: uid/gid 1000, locked password, home dir (base-appropriate path), `!` shell-allowed login shell but no password
- [ ] 1.3 Write `/etc/subuid` and `/etc/subgid` with `core:100000:65536` (fail build if entries exist or uid/gid 1000 taken)
- [ ] 1.4 Create linger marker `/var/lib/systemd/linger/core` in the build
- [ ] 1.5 Keep `bootc container lint` passing; keep everything else untouched

## 2. Verification

- [ ] 2.1 `podman build -t localhost/guest containers/guest` succeeds (arm64 locally; amd64 in CI)
- [ ] 2.2 Boot the image (QEMU or CI guest): `id core` → uid=1000; `su - core -c 'podman info'` succeeds and shows rootless mode
- [ ] 2.3 As `core`: `podman run --rm docker.io/library/hello-world` exits 0
- [ ] 2.4 Reboot without any login; after boot, `/run/user/1000` exists and `loginctl list-users` shows `core` with linger `yes`
- [ ] 2.5 Update `containers/guest/README.md`: rootless section (core user, linger, what homelab relies on) + accepted-risk notes updated

## 3. Publish and hand off

- [ ] 3.1 Merge; confirm `.github/workflows/build.yml` publishes dated/sha/`latest` tags for `guest`
- [ ] 3.2 Verify cosign signature on the new `latest`
- [ ] 3.3 Notify/land homelab `rootless-quadlets` prerequisite: merge order is this change first, then homelab rootless change consumes the new image
- [ ] 3.4 Track dependent verification in homelab stage-2 tasks (boot test with real homelab CI image pull)
