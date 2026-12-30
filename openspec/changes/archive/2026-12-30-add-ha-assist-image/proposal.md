# Proposal

## Why

There is no bootc-based, headless image for Home Assistant voice satellite hardware. Running [linux-voice-assistant](https://github.com/OHF-Voice/linux-voice-assistant) (LVA) on a Raspberry Pi means hand-assembling an OS plus container, audio setup, and per-device upkeep. A dedicated image in this repo gives every assist box the same immutable, auto-updating, appliance-style OS: boot it, plug in USB audio, and the satellite appears in Home Assistant.

## What Changes

- New image `containers/ha-assist` (`ghcr.io/kevindurb/ha-assist`), based on `quay.io/fedora/fedora-bootc:44`, platform `linux/arm64`: a headless Raspberry Pi 4/5 voice-satellite appliance.
- PipeWire + WirePlumber + PulseAudio compatibility on the host; USB Audio Class speakerphones (Jabra Speak 510 / PHS002W class) work with stock `snd-usb-audio` — no custom kernel modules.
- Dedicated `ha-assist` user (uid 1000, lingering) runs PipeWire/WirePlumber as user services. LVA runs as a **rootless podman quadlet** (`/etc/containers/systemd/users/1000/ha-assist.container`): host networking, `/dev/snd` passthrough, the user's PipeWire socket mounted, `AutoUpdate=registry`, persistent named volumes for `/app/configuration` and downloaded wake-word models.
- LVA configured via `/etc/ha-assist/assist.env` (documented defaults; encryption key generated on first start, read from the volume for HA pairing).
- OpenSSH server enabled (key-only), avahi for mDNS, static hostname `ha-assist`, SELinux enforcing, firewall left at bootc defaults.
- CI: new `ha-assist` job in `.github/workflows/build.yml` → `reusable-build.yml`, `arch: linux/arm64` (existing `ubuntu-24.04-arm` runner path). Builds/signs/pushes the container only.
- SD-card raw image built **locally**, not in CI (osbuild needs nested user namespaces, blocked on GitHub runners): new `just build-ha-assist-image` recipe producing `dist/ha-assist/*.raw(.xz)`; board UEFI firmware (Pi 4 EDK2 / Pi 5 rpi5-uefi, pinned + sha256-verified) merged into the ESP of the raw image. Pi 5 support is experimental.
- `README.md` image table row + new `containers/ha-assist/README.md` (flashing, pairing, tuning).

No existing images or workflows change.

## Capabilities

### New Capabilities
- `ha-assist-image`: A bootc-based Raspberry Pi appliance image that presents a Home Assistant voice satellite (linux-voice-assistant) with USB audio out of the box, auto-updating OS and container, and a documented path to a flashable SD-card image.

### Modified Capabilities
<!-- None: no existing specs under openspec/specs/. -->

## Impact

- **New files**: `containers/ha-assist/{Containerfile,README.md,overlay/...}`, `justfile` recipe `build-ha-assist-image`, new job in `.github/workflows/build.yml`.
- **Docs**: `README.md` (image table row), `containers/ha-assist/README.md` (flash/pair/tune).
- **Registries**: publishes `ghcr.io/kevindurb/ha-assist` (public, same as other images).
- **Dependencies**: `ghcr.io/ohf-voice/linux-voice-assistant` (multi-arch, upstream), Fedora 44 aarch64.
- **Out of scope**: Pi 3 / Zero 2 W, HAT-based mics (seeed-voicecard etc.), Bluetooth speakerphone mode, Snapcast / Music Assistant integration, wake-word training UI, HA-side configuration, Pi 5 beyond best-effort experimental boot.
- **Hardware note**: developed for USB speakerphones (Jabra Speak 510 / PHS002W). No hardware in CI; first real boot happens on the user's bench.
