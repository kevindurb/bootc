## Why

Only the Proxmox VE image has an automated "it boots" check. The other eleven bootable images in this repository ship with no boot validation at all: a broken kernel, initramfs, bootloader config, or composefs setup would be discovered only after the weekly rebuild publishes `:latest`. The existing PVE boot test is written as a one-off workflow, so it cannot simply be listed over the other images — its slirp networking fixture, PVE-specific checks, and hard-coded assumptions are tangled together.

## What Changes

- Add a reusable `reusable-boottest.yml` workflow (workflow_call): pulls `ghcr.io/kevindurb/<image>:latest`, optionally overlays `tests/boottest/<image>/overlay/` onto it, installs to a raw disk with `bootc install to-filesystem`, boots it under QEMU/KVM with OVMF, waits for SSH on 127.0.0.1:8122, and asserts the common boot bar.
- Add a scheduled `boottest.yml` workflow: weekly (Sunday 10:30 UTC, after the weekly build) plus `workflow_dispatch`, running the matrix of all bootable x86_64 images on `ubuntu-latest` and `ha-assist` on `ubuntu-24.04-arm`.
- Common boot bar for every image: SSH reachable, `systemctl is-system-running` is `running` or `degraded`, no failed systemd units except those listed per-image in `tests/boottest/<image>/ignore-units` (for units that cannot succeed on CI hardware, e.g. GPU/Apple-hardware daemons). Per-image extras live in `tests/boottest/<image>/verify.sh`.
- Migrate the PVE-specific fixtures (slirp `interfaces`/`hosts`, `pveversion`/`zpool`/`pveproxy` checks) into `tests/boottest/proxmox-ve/` and delete `pve-boottest.yml`; the PVE leg of the matrix replaces it.
- Excluded from the matrix: `dev-scripts` (not bootable), `iso` (installer builder), `m1-macbook` (Asahi boot chain cannot run under QEMU).
- All matrix legs are required; there is no continue-on-error. `steamdeck` and `ha-assist` are included but watched for first-run failures (disk headroom, arm64 emulation path).

## Capabilities

### New Capabilities
- `boot-testing`: Automated QEMU-based boot verification of every published image in CI — what it covers (matrix, common bar, per-image hooks), how it runs (schedule, runners, firmware), and how failures surface.

### Modified Capabilities
<!-- None. The proxmox-ve-image spec's "Boot in QEMU for validation" scenario remains satisfied by the generic harness; no requirement text changes. -->

## Impact

- Affected code: `.github/workflows/` (new `boottest.yml`, `reusable-boottest.yml`; remove `pve-boottest.yml`), new `tests/boottest/<image>/` fixture tree, `containers/proxmox-ve/README.md` (CI reference), new `tests/boottest/README.md` documenting the fixture contract.
- Affected systems: GitHub Actions runners (`ubuntu-latest`, `ubuntu-24.04-arm`); ghcr.io pulls of all published images; weekly CI minutes increase by roughly the number of matrix legs (~11).
- No image contents change; no container builds change.
