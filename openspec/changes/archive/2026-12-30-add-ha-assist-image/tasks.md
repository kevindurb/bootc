# Tasks

## 1. Image scaffolding
- [x] 1.1 Create `containers/ha-assist/Containerfile` from `quay.io/fedora/fedora-bootc:44`; install `pipewire pipewire-pulseaudio pipewire-alsa wireplumber alsa-utils pipewire-utils podman openssh-server avahi-daemon`; `dnf clean all`; `bootc container lint`.
- [x] 1.2 Create `ha-assist` user (uid 1000, home `/var/home/ha-assist`, locked password, groups `audio`), `/var/lib/systemd/linger/ha-assist` stamp file, `/etc/subuid`/`subgid` entries.
- [x] 1.3 Create `/var/home/ha-assist` ownership and `.ssh` dir placeholder (0600/0700), and `/etc/ha-assist/` for the env file.
- [x] 1.4 Enable user services build-time: `systemctl --global enable pipewire.socket pipewire-pulse.socket wireplumber.service podman-auto-update.timer` and `systemctl enable sshd avahi-daemon`.
- [x] 1.5 Set static hostname `ha-assist` (`/etc/hostname`).
- [x] 1.6 `chmod`/verify `overlay/` tree, `bootc container lint` passes.

## 2. LVA quadlet and configuration
- [x] 2.1 `overlay/etc/containers/systemd/users/1000/ha-assist.container`: `Network=host`, `AddDevice=/dev/snd`, `Volume=%t:%t:Z`, volumes `ha-assist-config:/app/configuration`, `ha-assist-wakewords:/app/wakewords` (named volumes), `EnvironmentFile=-/etc/ha-assist/assist.env`, `AutoUpdate=registry`, `Restart=always`, generous start timeout, `WantedBy=default.target` semantics for the user manager.
- [x] 2.2 `overlay/etc/ha-assist/assist.env`: commented, sane defaults (`CLIENT_NAME`, auto audio devices, `LVA_*` runtime paths, `ENABLE_ENCRYPTION` note) matching upstream `.env.example`.
- [x] 2.3 Quadlet syntax check (`podman quadlet list` or `systemd-analyze --user verify` equivalent on the host; otherwise visual lint + first boot test).

## 3. CI
- [x] 3.1 Add `ha-assist` job to `.github/workflows/build.yml` (`needs: []`, `arch: linux/arm64`, image name `ha-assist`).
- [x] 3.2 Verify the `reusable-build.yml` path needs no changes (tags/labels/cosign all generic).

## 4. Raw SD-image recipe
- [x] 4.1 `just build-ha-assist-image TARGET` recipe: requires sudo; builds `localhost/ha-assist` for `linux/arm64`; runs `image-builder` (same tool/flags style as existing `build-image` recipe) with `--bootc-ref localhost/ha-assist --bootc-default-fs ext4 --target-arch aarch64 --type raw --blueprint containers/ha-assist/blueprint.toml`.
- [x] 4.2 `containers/ha-assist/blueprint.toml`: one user `ha-assist`, SSH key read from `ASSIST_SSH_KEY_FILE` (recipe fails fast with instructions if missing), NOPASSWD sudo wheel entry, rootfs ext4, DOS disk layout for pi4 (ESP `part_type=06`), GPT for pi5.
- [x] 4.3 UEFI merge step in the recipe: pinned firmware release + sha256 (Pi 4: pftf/RPi4; Pi 5: worproject/rpi5-uefi), loop-mount ESP, rsync firmware in, unmount; abort on checksum/mount failure; `xz -T0` output to `dist/ha-assist/`.
- [x] 4.4 Pi 4 EEPROM note + Pi 5 "experimental" warning in recipe output and docs.

## 5. Docs
- [x] 5.1 `containers/ha-assist/README.md`: what it is, flashing (DD/arm-image-installer), first boot, HA pairing (encryption key via `sudo -u ha-assist podman exec ha-assist cat /app/configuration/encryption.key`), common env overrides, audio device selection, auto-update behavior, troubleshooting (logs: `journalctl --user -u ha-assist`), Pi 5 caveats, `just build-ha-assist-image` usage.
- [x] 5.2 Root `README.md`: add `ha-assist` row to the image table + pointer to the image README.

## 6. Validation
- [x] 6.1 `podman build --platform linux/arm64` succeeds locally (or document need for ARM host/QEMU).
- [x] 6.2 `bootc container lint` clean.
- [x] 6.3 Static review of quadlet against LVA upstream compose for flag parity (esp. env vars, XDG paths, group `audio`).
- [ ] 6.4 (Post-merge / on hardware) flash to SD, boot Pi 4 with Jabra, confirm HA discovery and wake-word round trip; record result in the PR.
- [ ] 6.5 Open PR; confirm CI green (image build + cosign) before merge.

## Notes / open questions
- LVA pinning: default `:latest` with auto-update; switching to a version pin is a one-line change to `assist.env`/quadlet — document, don't implement a bump automation now.
- If `/etc/containers/systemd/users/<uid>/` quadlets misbehave on F44, fallback is a plain `user@1000` drop-in unit + `podman run` script; decide during 1.4/2.3 verification.
