# ha-assist-image Specification

## Purpose

Defines the behavior of the `ha-assist` bootc image: an immutable, self-updating Raspberry Pi 4/5 appliance that turns a USB speakerphone into a Home Assistant voice satellite via linux-voice-assistant (LVA), with no desktop, no manual service setup, and a reproducible SD-card image build.

## ADDED Requirements

### Requirement: Bootable appliance on supported hardware
The image SHALL boot on Raspberry Pi 4 and (experimentally) Raspberry Pi 5 from an SD card built from the raw image, with no manual first-boot provisioning beyond optionally supplying an SSH public key.

#### Scenario: Flash and boot on Pi 4
- **WHEN** the SD card is written with the raw image and booted on a Raspberry Pi 4 with UEFI-compatible firmware
- **THEN** the system reaches a multi-user target with networking via DHCP and no interactive setup is required

#### Scenario: Unsupported hardware
- **WHEN** the image is booted on Raspberry Pi 3 / Zero 2 W / Pi 1/2
- **THEN** it is out of scope; no boot guarantee is made

### Requirement: USB audio works without configuration
The image SHALL enumerate USB Audio Class devices with the in-kernel `snd-usb-audio` driver and expose them to PipeWire with no extra packages, modules, or device-tree overlays.

#### Scenario: Jabra Speak 510 (or PHS002W-class speakerphone) plugged in
- **WHEN** the USB speakerphone is attached and the user services are up
- **THEN** `pw-cli list-objects` (or `pactl list sources/sinks`) shows its capture source and playback sink, and LVA can open them as the default audio input/output

### Requirement: Voice satellite runs supervised and restarts itself
LVA SHALL run as a rootless systemd user service (podman quadlet) under a dedicated `ha-assist` account (uid 1000), started automatically at boot and restarted on failure, with no root login required.

#### Scenario: Boot with network present
- **WHEN** the system finishes booting
- **THEN** the `ha-assist` user session is running (linger enabled), PipeWire/PipeWire-Pulse/WirePlumber are up for that user, and the `ha-assist` container unit reaches `active` without any login

#### Scenario: LVA container crashes
- **WHEN** the LVA process exits non-zero inside the container or the container dies
- **THEN** systemd restarts the service (restart=always with start limit), without recreating volumes

### Requirement: Home Assistant discovery without manual network config
The satellite SHALL be discoverable by Home Assistant via mDNS/zeroconf immediately after first boot, and SHALL accept pairing over the ESPHome API (port 6053) with optional encryption.

#### Scenario: Fresh boot on a LAN with Home Assistant
- **WHEN** the box powers on on a LAN running Home Assistant
- **THEN** HA discovers the satellite via zeroconf and it can be added as an ESPHome device; the encryption key is readable from `/app/configuration/encryption.key` inside the `ha-assist-config` volume

### Requirement: State persists across reboots and updates
Wake-word selection, HA preferences, encryption key, and downloaded wake-word models SHALL survive reboots, `bootc upgrade`, and LVA image auto-updates.

#### Scenario: OS update via bootc
- **WHEN** `bootc upgrade` stages and reboots into a new OS deployment
- **THEN** named volumes `ha-assist-config` and `ha-assist-wakewords` are re-attached and LVA comes up with prior settings intact

#### Scenario: LVA auto-update
- **WHEN** `podman auto-update` (systemd user timer) pulls a newer `:latest`
- **THEN** the container is replaced without data loss and the old image is pruned per policy

### Requirement: Minimal, key-only remote administration
The image SHALL run sshd with password authentication disabled; the image creates no password-bearing default account.

#### Scenario: SSH access
- **WHEN** a public key was supplied at image build time (blueprint/`ASSIST_SSH_KEY_FILE`)
- **THEN** key-based login to `ha-assist` succeeds and password authentication is refused

### Requirement: Reproducible SD-card image build
The repo SHALL provide a documented `just` recipe that produces a flashable raw image for `pi4` (and experimental `pi5`) from the published container image, merging the pinned board UEFI firmware into the ESP.

#### Scenario: Build on an arm64 Linux host with podman and sudo
- **WHEN** `just build-ha-assist-image pi4` (or `pi5`) is run
- **THEN** `dist/ha-assist/` contains a raw image whose ESP has the merged UEFI firmware (pinned version, checksum-verified at build time) and flashing + boot instructions are printed

#### Scenario: Firmware download fails or checksum mismatch
- **WHEN** the pinned firmware cannot be fetched or fails verification
- **THEN** the build aborts before producing an unflashable image

### Requirement: CI builds and signs the container image
GitHub Actions SHALL build and sign `ghcr.io/kevindurb/ha-assist` for `linux/arm64` on every push to main and on the weekly schedule, using the existing reusable build workflow.

#### Scenario: Push to main
- **WHEN** a commit touching `containers/ha-assist/**` (or any path, matching repo defaults) lands on main
- **THEN** the `ha-assist` job builds, pushes, and cosign-signs `ghcr.io/kevindurb/ha-assist:latest` (+ sha tag + dated tag on schedule)
