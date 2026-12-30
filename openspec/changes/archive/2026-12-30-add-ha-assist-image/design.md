# Design: ha-assist image

## Context

Target appliance: Raspberry Pi 4 (tested target) / Pi 5 (experimental), headless, with a USB speakerphone (Jabra Speak 510 / PHS002W class — USB Audio Class, mic + speaker, built-in echo cancellation). Home Assistant discovers it and streams Assist audio over the ESPHome API.

Repo constraints (from reading the tree): images live in `containers/<name>/`, build via `.github/workflows/build.yml` + `reusable-build.yml` (supports `linux/arm64` on `ubuntu-24.04-arm`), bootc-fedora based, signed with cosign, floating `:44`-style tags, README table documents each image.

## Goals / Non-Goals

Goals: immutable OS, zero-touch boot to a working satellite, auto-updates (OS + container), documented flashing path, minimal attack surface.

Non-goals: HAT audio boards, Pi 3/Zero, multi-room audio, HA-side config, Secure Boot (Pi UEFI firmwares don't do it meaningfully).

## Decisions

### Base: `quay.io/fedora/fedora-bootc:44` (arm64)
Headless appliance; kinoite/desktop bases would carry an entire KDE stack for nothing. Not based on kinoite-derived images (they are for user workstations). Fedora 44 matches the rest of the repo. Multi-arch manifest confirmed to include `linux/arm64` (`44-arm64` tags exist).

### Audio: PipeWire + WirePlumber as *user* services of a dedicated `ha-assist` user (uid 1000)
- Mirrors LVA's upstream deployment docs (PulseAudio protocol on `/run/user/1000/pulse/native`).
- PipeWire system (per-machine) mode is explicitly discouraged upstream; user instance + `loginctl enable-linger` (we stamp `/var/lib/systemd/linger/ha-assist` at build time) gives a runtime dir at boot without a login.
- `systemctl --global enable` at image build time wires `pipewire.socket`, `pipewire-pulse.socket`, `wireplumber.service` into `default.target.wants` for all users.
- Jabra needs no extra packages; `snd-usb-audio` is in the stock kernel. `alsa-utils` and `pipewire-utils`(`pw-cli`) are included purely for debugging.
- Mic volume/echo handling stays inside LVA settings; nothing Pi-specific needed.

### LVA as rootless quadlet, not a system service
- File: `/etc/containers/systemd/users/1000/ha-assist.container` (admin-provided per-user quadlet, podman ≥ 4.9; F44 ships podman 5.x). Managed by the user's systemd instance, uses that user's podman storage and runtime dir.
- `Network=host` — LVA serves the ESPHome API on :6053 and needs host UDP/mDNS for zeroconf; no port mapping gymnastics.
- `AddDevice=/dev/snd`; `Volume=%t:%t` (XDG_RUNTIME_DIR) for the Pulse socket; named volumes `ha-assist-config:/app/configuration` (encryption key, preferences, renamed/persisted) and `ha-assist-wakewords:/app/wakewords` (models downloaded at first run, kept across updates).
- `AutoUpdate=registry` + user `podman-auto-update.timer` (enabled globally) → app updates itself; `bootc upgrade` handles the OS. One-line disable documented.
- Env file `/etc/ha-assist/assist.env`: `LVA_XDG_RUNTIME_DIR`, `LVA_PULSE_SERVER`, `LVA_PULSE_COOKIE`, optional `CLIENT_NAME`, `AUDIO_INPUT_DEVICE`/`AUDIO_OUTPUT_DEVICE` (default: PulseAudio default — correct for a single USB device), `ENABLE_ENCRYPTION` left at LVA default (enabled), optional `NETWORK_INTERFACE`. Names verified against LVA `.env.example`.
- SELinux stays enforcing; the runtime-dir mount uses `:Z` (relabels the tiny tmpfs runtime dir; the owning user is `unconfined_t` on Fedora, so relabeling is safe). Fallback documented in README (`SecurityLabelDisable=true`) if denials appear on a stricter policy.

### Naming: `ha-assist` / `ghcr.io/kevindurb/ha-assist`
Short, consistent with repo conventions (`htpc`, `wg-hub`…).

### Raw SD image: local build + UEFI merge (not CI)
- GitHub-hosted runners cannot run osbuild (nested user namespaces blocked by AppArmor — this is why the ci-runner qcow2 is built offline). So `just build-ha-assist-image [pi4|pi5]` runs locally with sudo.
- Steps: build container → `image-builder` raw (`--target-arch aarch64`, `--rootfs ext4`) → loop-mount ESP → fetch board UEFI firmware (Pi 4: pftf/RPi4 EDK2; Pi 5: worproject/rpi5-uefi), pinned by release tag + sha256 → merge into ESP → unmount → report SHA256 for flashing.
- Why UEFI and not the U-Boot/`arm-image-installer` path: upstream bootupd never copies RPi firmware into the ESP; the community workaround is admitted broken upstream, and `bootc-image-builder` has no Pi target. Merging UEFI firmware is the currently documented-working route on Fedora 44 (Pi 5 community reports, Oct–Dec 2026). Pi 5 remains experimental: USB works, some peripheral/network/functionality gaps remain per upstream reports.
- Blueprint seeds exactly one user `ha-assist` with the SSH public key from `ASSIST_SSH_KEY_FILE` (default `~/.ssh/id_ed25519.pub`) and NOPASSWD sudo; without a key the build aborts with instructions (appliance-only boxes are pointless to brick you out of). Image also gets a static hostname `ha-assist`.
- Pi 4 with an old EEPROM (pre-2020) that only reads MBR needs `rpi-eeprom-update` once — documented, not automated.

### CI: build container only
New `ha-assist` job in `build.yml` calling `reusable-build.yml` with `arch: linux/arm64` on the existing `ubuntu-24.04-arm` runner. Signs with the repo's existing cosign key. Raw image intentionally excluded (above).

### SSH and access
`sshd` installed and enabled; `ha-assist` has a locked password (key-only). PasswordAuthentication left at stock default but effectively unused since no account has a password. avahi-daemon enabled for mDNS hygiene (HA zeroconf does not depend on it, but `.local` resolution and general LAN sanity do). No firewalld — matches bootc defaults for a LAN appliance; documented.

### First-boot experience
Power on → DHCP → PipeWire up → LVA container pulls `:latest` (first pull on slow SD cards takes a while; start-limit-interval relaxed via `start_timeout_sec`/`Restart=always` + documented wait) → appears in HA via zeroconf → user pairs, enters key from `/app/configuration/encryption.key` (one `podman exec … cat` command in the README).

## Risks / trade-offs

- **Pinning**: `:latest` LVA tag auto-tracks upstream (intentional for appliances; `assist.env` documents pinning to a version tag if desired).
- **First-pairing UX** requires one host command to read the encryption key — inherent to LVA, unavoidable.
- **SD card longevity**: Fedora + container writes; recommend quality SD/USB boot media; documented, not solved.
- **No hardware in CI**: correctness of audio wiring rests on the Jabra being plain UAC; first real boot may reveal ordering issues → fix via `AUDIO_INPUT_DEVICE`/`AUDIO_OUTPUT_DEVICE` documented in README.
- **UEFI merge mutates the image outside the container build** — acceptable for a boot artifact; checksum + pin make it reproducible; Pi bootloader update story documented (EEPROM is board-side, independent of OS).
