# Boot test fixtures

Per-image fixtures for the boot test (`.github/workflows/boottest.yml`, driven by
`.github/workflows/reusable-boottest.yml`). Each in-scope image may provide:

```
tests/boottest/<image>/
  overlay/         # optional; contents are COPYed over the pulled image before booting
  overlay.<arch>/      # optional; like overlay/ but only for that arch (e.g. overlay.arm64/); preferred over overlay/ when both exist and the leg runs that arch
  ignore-units         # optional; failed units to allowlist, one per line (see below)
  ignore-units.<arch>  # optional; arch-specific allowlist, wins over ignore-units when both exist
  verify.sh            # optional; run over SSH after the common boot bar passes
```

## The common bar (every image, no fixture needed)

The harness installs `ghcr.io/kevindurb/<image>:latest` to a raw disk with
`bootc install to-filesystem`, boots it under QEMU, then SSHes to
`127.0.0.1:8122` (slirp hostfwd) and asserts:

1. `systemctl is-system-running` reports `running` or `degraded`
2. `systemctl --failed` lists no units, excluding any listed in
   `tests/boottest/<image>/ignore-units` (one unit per line, `#` comments allowed)

Both must hold. Serial is logged to a file and uploaded as a workflow artifact
on every run, but is not used as a gate.

`ignore-units` is for units that cannot succeed outside the real target
hardware — e.g. `mbpfan.service` on a non-Apple QEMU guest, NVIDIA units
without a GPU, per-user managers with no session in a headless VM. One
entry per line, matched as an extended regex against the bare unit name
(whole-line match), `#` comments and blank lines allowed. Each entry needs a
comment saying why. Do not use it for units that fail for reasons unrelated
to the test environment; fix those instead. If the failures are specific to
one architecture (e.g. emulated arm64 legs under TCG time out on
`systemd-hwdb-update`), use `ignore-units.<arch>` (e.g. `ignore-units.arm64`)
instead — when present, it takes precedence over `ignore-units`, so other
arches keep the stricter set.

The harness enables sshd/ssh in the test image but never installs packages. If
an image ships no sshd unit, the leg fails loudly — fix it with an `overlay/`
that installs/enables one, or fix the image.

## `overlay/`

Copied onto the pulled image (`COPY . /`) before `bootc install`. Use it when an
image cannot boot under slirp as-is. Example: `proxmox-ve/overlay/` replaces
`/etc/network/interfaces` with a static `enp0s2` (10.0.2.15) config and `/etc/hosts`
to match, because the image ships no network configuration at all (networking
is seed-provided at first boot; the seedless boot test supplies the NIC config
via this overlay, plus a `90-boottest-no-network.cfg` cloud-init drop-in that
disables cloud-init networking so the static config is the only one applied).

When the arch-specific overlay `overlay.<arch>/` (e.g. `overlay.arm64/`)
exists, the leg for that arch uses it instead of `overlay/` — use it when the
fixture content differs by architecture (the aarch64 `virt` machine names the
slirp NIC `enp0s1`, not `enp0s2`). See `proxmox-ve/overlay.arm64/`.

## `verify.sh`

Executed over SSH as root after the common bar passes:
`ssh … root@127.0.0.1 bash -s < tests/boottest/<image>/verify.sh`.

- Exit non-zero to fail the leg.
- Keep it fast (< 5 min); the guest is a throwaway install.
- Assume nothing the common bar did not check; check what is specific to the image.

## Adding an image

1. Add it to the matrix in `.github/workflows/boottest.yml` (with `arch`,
   `runner`, `disk_gb`, `memory_mb`, `bootloader` if the defaults do not fit).
2. If it needs boot-time tweaks, add `overlay/`; if it needs image-specific
   assertions, add `verify.sh`; for units that cannot succeed in CI, add
   `ignore-units`.
3. Images that cannot boot under QEMU (`m1-macbook`) or are not bootable
   (`dev-scripts`, `iso`) stay out of the matrix — note why in the matrix entry.

To iterate on a single leg without running the whole matrix:

```sh
gh workflow run boottest.yml --field only=steamdeck
```

`only=<image>` selects every matrix leg for that image — for images with
both an amd64 and an arm64 leg (`guest`, `proxmox-ve`) both run.

## Debugging a failing leg

Download the `boottest-serial-<image>-<arch>` artifact from the failed run. Run the steps from
`reusable-boottest.yml` locally with the same commands; the only runner-specific
bits are package install and `/dev/kvm` access.
