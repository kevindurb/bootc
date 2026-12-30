# boot-testing Specification

## Purpose
TBD - created by archiving change boottest-all-images. Update Purpose after archive.

## Requirements

### Requirement: Every published bootable image is boot-tested on a schedule
The repository SHALL run an automated boot test for every image it publishes that is capable of booting under QEMU, on a weekly schedule aligned with the weekly image build, and on manual dispatch. The matrix SHALL cover all x86_64 images (`debian-trixie`, `proxmox-ve`, `guest`, `kinoite`, `macbook`, `family-macbook`, `htpc`, `tablet`, `workstation`, `steamdeck`) and the arm64 image (`ha-assist`). `dev-scripts` (not bootable), `iso` (installer builder), and `m1-macbook` (Asahi boot chain, cannot run under QEMU) SHALL be excluded.

#### Scenario: Weekly matrix runs after the build
- **WHEN** the weekly schedule fires (Sunday 10:30 UTC)
- **THEN** the boot test workflow runs one leg per in-scope image
- **AND** each leg installs and boots the current `:latest` build from ghcr.io

#### Scenario: Manual dispatch
- **WHEN** a maintainer dispatches the workflow manually
- **THEN** the same matrix runs without waiting for the schedule

#### Scenario: Excluded images are absent
- **WHEN** the workflow definition is inspected
- **THEN** `dev-scripts`, `iso`, and `m1-macbook` do not appear in the matrix

### Requirement: Common boot bar for every image
Every matrix leg SHALL verify, over SSH on 127.0.0.1:8122, that (a) the system reaches a state where SSH answers, (b) `systemctl is-system-running` reports `running` or `degraded`, and (c) `systemctl --failed` lists no units, except those named in an optional per-image `tests/boottest/<image>/ignore-units` file (one unit per line, for units that cannot succeed on CI hardware, each with a justifying comment). A leg SHALL NOT pass with any other failed unit.

#### Scenario: Healthy image passes
- **WHEN** an image boots and reaches multi-user or graphical target with all units started
- **THEN** its leg passes the common boot bar

#### Scenario: Failed unit fails the leg
- **WHEN** any systemd unit not listed in the image's `ignore-units` is in failed state after boot
- **THEN** the leg fails

#### Scenario: VM-incompatible unit is allowlisted
- **WHEN** the only failed units are listed in the image's `ignore-units` with a justifying comment
- **THEN** the leg passes the common boot bar

#### Scenario: Serial console is not used as the gate
- **WHEN** the image lacks a serial getty
- **THEN** the leg can still pass, because readiness is determined via SSH, and the serial log is retained only as a debugging artifact

### Requirement: Per-image verification hook
The harness SHALL support an optional `tests/boottest/<image>/verify.sh`, executed over SSH after the common boot bar passes, whose non-zero exit fails the leg. PVE-specific checks (kernel is the Proxmox kernel, `pveversion`, ZFS module loads, `pveproxy` on port 8006, `pvedaemon`/`pve-cluster`/`pvestatd` active, `enp0s2` present) SHALL be carried over into `tests/boottest/proxmox-ve/verify.sh` with no loss of coverage.

#### Scenario: PVE-specific checks preserved
- **WHEN** the proxmox-ve leg runs
- **THEN** the common boot bar passes AND the PVE verification script runs and passes (or fails the leg)

#### Scenario: Image without hook
- **WHEN** an image has no `verify.sh`
- **THEN** the leg passes on the common boot bar alone

### Requirement: Per-image boot fixture mechanism
The harness SHALL support an optional `tests/boottest/<image>/overlay/` directory that is layered onto the pulled image before installation, for images that cannot boot under the default slirp network configuration. The PVE leg SHALL use this mechanism to supply its slirp-specific `/etc/network/interfaces` and `/etc/hosts`, replacing the inline fixtures in the former `pve-boottest.yml`.

#### Scenario: PVE boots with slirp overlay
- **WHEN** the proxmox-ve leg builds its test image
- **THEN** the overlay provides the slirp static configuration and the guest reaches SSH at 10.0.2.15

#### Scenario: Overlay absent
- **WHEN** an image has no `overlay/` directory
- **THEN** the harness boots the unmodified published image

### Requirement: Hardware-appropriate virtualization per architecture
The harness SHALL boot x86_64 images on `ubuntu-latest` using QEMU with OVMF firmware and KVM when available (TCG otherwise), with `-cpu qemu64`. The arm64 image SHALL run on `ubuntu-24.04-arm` with `qemu-system-aarch64`, `-machine virt`, and edk2/AAVMF firmware.

#### Scenario: x86_64 leg
- **WHEN** an x86_64 image boots in CI
- **THEN** it uses OVMF pflash, `qemu64`, and KVM if `/dev/kvm` is writable

#### Scenario: arm64 leg
- **WHEN** the ha-assist leg runs
- **THEN** it boots on `ubuntu-24.04-arm` with edk2 firmware on a `virt` machine

### Requirement: Failures are loud and diagnosable
Every matrix leg SHALL fail the workflow on error (no `continue-on-error`), and the serial console log SHALL be uploaded as a workflow artifact (7-day retention) on every leg, pass or fail.

#### Scenario: Boot failure diagnostics
- **WHEN** a leg fails at any stage
- **THEN** the workflow is red
- **AND** the serial log is available as an artifact for debugging

### Requirement: The one-off PVE workflow is retired
`.github/workflows/pve-boottest.yml` SHALL be removed, and its unique coverage SHALL be reproduced by the `proxmox-ve` matrix leg.

#### Scenario: Single workflow remains
- **WHEN** the change lands
- **THEN** no `pve-boottest.yml` exists
- **AND** `boottest.yml` covers the PVE leg including its verification script
