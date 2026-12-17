# ha-assist

Headless Raspberry Pi 4/5 image that turns a USB speakerphone into a Home
Assistant voice satellite. Boot, plug in the mic/speaker, and the satellite
appears in Home Assistant over the ESPHome API — no manual service setup.

- **Base**: `quay.io/fedora/fedora-bootc:44` (aarch64)
- **Voice**: [linux-voice-assistant](https://github.com/OHF-Voice/linux-voice-assistant)
  (LVA) in a rootless podman quadlet (`ghcr.io/ohf-voice/linux-voice-assistant:latest`)
- **Audio**: PipeWire + WirePlumber as user services of the dedicated
  `ha-assist` user (uid 1000); USB Audio Class devices work out of the box
  (`snd-usb-audio`), no extra drivers or DT overlays
- **OS updates**: `bootc upgrade`; **app updates**: `podman auto-update`
  (registry) via `podman-auto-update.timer` — both automatic
- **Management**: key-only SSH as `ha-assist` (NOPASSWD sudo), avahi mDNS,
  static hostname `ha-assist`

The image is published as `ghcr.io/kevindurb/ha-assist` by CI on every push to
`main`. The SD-card image is built locally with `just build-ha-assist-image`
(see below).

## Flashing

Build the SD-card image (requires sudo, and an aarch64-capable build host —
an arm64 machine, or x86_64 with working qemu-user/binfmt for
`linux/arm64` builds — plus podman; set `ASSIST_SSH_KEY_FILE` or provide
`~/.ssh/id_ed25519.pub`):

> Building on a plain x86_64 host without qemu `binfmt_misc` handlers for
> aarch64 fails with `exec format error`/`missing dynamic library` during the
> `podman build --platform linux/arm64` step; use an arm64 host (CI runners,
> another Pi) or install/register `qemu-user-static` first.

```console
$ sudo just build-ha-assist-image pi4    # or: pi5 (experimental)
...
Done: dist/ha-assist/ha-assist-pi4.raw.xz
```

This builds `localhost/ha-assist` for linux/arm64, assembles a raw image with
[image-builder](https://github.com/osbuild/image-builder) (bootc `raw` type,
ext4 root, DOS partition table for pi4 with a FAT16 ESP, GPT for pi5), merges
the pinned UEFI firmware into the ESP (pftf RPi4 v1.53 for pi4,
worproject/rpi5-uefi v0.3 for pi5 — both pinned by SHA256 in the recipe), and
compresses the result.

Flash it (double-check the device!):

```console
$ xzcat dist/ha-assist/ha-assist-pi4.raw.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress
```

(`Raspberry Pi Imager` or `arm-image-installer` work too — the image is plain
raw and contains its own bootloader.)

> **Pi 4 EEPROM:** boards with a very old EEPROM (pre-2020) may not boot the
> UEFI firmware. Boot a Raspberry Pi OS card once and run `sudo rpi-eeprom-update -a`,
> then reflash. Newer EEPROMs (with the GPT- and MBR-capable bootloader) work
> out of the box.

> **Pi 5 is experimental**: booting goes through the community
> [worproject/rpi5-uefi](https://github.com/worproject/rpi5-uefi) firmware.
> Some peripherals (RP1 devices, some HATs/HAT+) may not work. pi4 is the
> tested target.

## First boot

1. Flash the SD card, insert it, connect Ethernet (or configure Wi-Fi via a
   `wpa_supplicant` drop-in before first boot — out of scope here), power on.
2. The Pi boots to multi-user with DHCP; no login or setup is required.
   First boot pulls the LVA image, which can take a few minutes on a slow SD
   card and slow uplink.
3. In Home Assistant: **Settings → Devices & services →
   Add integration → ESPHome**. The satellite should appear via zeroconf.
4. HA asks for the encryption key. Read it with:

   ```console
   $ ssh ha-assist@ha-assist.local
   $ sudo -u ha-assist podman exec ha-assist cat /app/configuration/encryption.key
   ```

5. Done. The wake word works out of the box (`okay_nabu` by default; change it
   in the LVA preferences in HA or via env vars, see below).

## Configuration

Everything LVA-related lives in `/etc/ha-assist/assist.env` (mounted into the
container via `EnvironmentFile=` in the quadlet). Defaults are sane; common
overrides:

| Variable | Default | Purpose |
|---|---|---|
| `CLIENT_NAME` | hostname | Name shown in Home Assistant |
| `AUDIO_INPUT_DEVICE` / `AUDIO_OUTPUT_DEVICE` | PulseAudio default | Pin devices by name (see below) |
| `MIC_VOLUME` | unset (HA-controlled) | Fixed mic volume, 1–100 |
| `NETWORK_INTERFACE` | unset | Pin the interface used for the API/zeroconf |
| `ENABLE_ENCRYPTION` | `1` (LVA default) | Set `0` to disable ESPHome encryption |
| `WAKE_MODEL` | `okay_nabu` (LVA default) | Wake word |

After editing: `ssh ha-assist@ha-assist.local "systemctl --user restart ha-assist"`
(the user manager stays up via linger, so no login is required).

### Audio device selection

With a single USB speakerphone the PulseAudio default is correct out of the
box. To see what PipeWire sees and pick devices explicitly:

```console
$ ssh ha-assist@ha-assist.local
$ pactl list sources short      # capture devices
$ pactl list sinks short        # playback devices
$ printf 'LIST_DEVICES="1"\n' >> /etc/ha-assist/assist.env   # then restart and read the log
$ journalctl --user -u ha-assist -n 100
```

Then set e.g. `AUDIO_INPUT_DEVICE="Jabra SPEAK 510 USB"` and
`AUDIO_OUTPUT_DEVICE="pulse"` (or a full device name from the list) in
`/etc/ha-assist/assist.env`. Remember to unset `LIST_DEVICES` afterwards —
with it set, LVA only lists devices and exits.

## Updates

- **OS**: standard bootc flow — `bootc upgrade` and reboot, or enable the
  automatic update timer if you want (`systemctl enable --now
  bootc-fetch-apply-updates.timer`). The image carries the OS, the quadlet,
  systemd units, and PipeWire config; `/var` (state, volumes, SSH keys) and
  `/etc` local edits survive upgrades.
- **LVA container**: `podman-auto-update.timer` (user unit, enabled for the
  `ha-assist` user) pulls `ghcr.io/ohf-voice/linux-voice-assistant:latest`
  and recreates the container in place. Configuration and wake-word models
  persist in the named volumes `ha-assist-config` and `ha-assist-wakewords`.
  To pin a version instead, edit `Image=` in
  `/etc/containers/systemd/users/1000/ha-assist.container` (or drop a drop-in)
  and restart the unit; `podman auto-update` then keeps that tag updated.

## Troubleshooting

```console
$ sudo -u ha-assist XDG_RUNTIME_DIR=/run/user/1000 systemctl --user status ha-assist
$ sudo -u ha-assist journalctl --user -u ha-assist -f          # LVA logs
$ journalctl --user -u pipewire -u wireplumber -b              # audio graph
$ pactl list short sinks && pactl list short sources           # device visibility
$ podman --version && systemctl --user list-timers podman-auto-update.timer
```

- **Satellite not discovered / pairing fails**: check that mDNS works on the
  LAN (`avahi-browse -a`), that port 6053 is reachable, and that the HA
  instance is on the same L2 segment or routes mDNS (or set
  `NETWORK_INTERFACE` explicitly). The encryption key must be the one inside
  the container (see "First boot") — it is generated on first start and
  persists in the `ha-assist-config` volume.
- **Container starts but no audio**: confirm `/dev/snd` is passed through
  (the quadlet has `AddDevice=/dev/snd`) and the `audio` group membership is
  intact (`id ha-assist`). Then check `journalctl --user -u ha-assist` for
  device-open errors and try explicit `AUDIO_INPUT_DEVICE` /
  `AUDIO_OUTPUT_DEVICE`.
- **First boot looks stuck**: the first `podman pull` of LVA (~1 GB) over a
  slow link takes a while; `Restart=always` and a 900 s start timeout keep
  systemd from giving up. Watch `journalctl -f` for pull progress.
- **SELinux denials**: the runtime-dir mount uses `:Z` (relabels the private
  tmpfs). If you see denials on a stricter policy, add
  `SecurityLabelDisable=true` to the quadlet (`[Container]` section) and
  `systemctl --user daemon-reload && systemctl --user restart ha-assist`.
- **Read-only checks**: `bootc status` shows the booted deployment;
  `rpm-ostree status` equivalents work as usual.

## Layout

- `Containerfile` — the image (Fedora bootc 44 + PipeWire/WirePlumber/podman)
- `overlay/etc/containers/systemd/users/1000/ha-assist.container` — the LVA
  quadlet (user manager, uid 1000)
- `overlay/etc/ha-assist/assist.env` — LVA environment (documented defaults)
- `blueprint.toml` — image-builder blueprint (user, SSH key, NOPASSWD sudo)
- `disk-pi4.toml` / `disk-pi5.toml` — partition layouts for the raw image
  (DOS/FAT16 ESP for Pi 4, GPT for Pi 5), appended by the build recipe
- `just build-ha-assist-image pi4|pi5` — builds the flashable SD-card image
