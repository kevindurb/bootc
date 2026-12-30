## Context

Today the only boot validation is `.github/workflows/pve-boottest.yml`: a single-image, weekly workflow that builds a slirp-networked variant of `ghcr.io/kevindurb/proxmox-ve:latest`, installs it to a raw disk with `bootc install to-filesystem`, boots it under QEMU/OVMF, waits for a `login:` prompt on serial, then for `systemctl` `running|degraded` over SSH, then runs PVE-specific checks. Everything else published from this repository — 11 other images — has no boot testing at all.

This change generalizes that workflow into a reusable harness plus a matrix, adds the remaining images, and deletes the one-off PVE workflow. No image contents change.

## Goals / Non-Goals

**Goals:**
- One reusable workflow (`reusable-boottest.yml`) that boot-tests one image per invocation.
- One scheduled workflow (`boottest.yml`) that runs the full matrix weekly after the build (Sun 10:30 UTC, mirroring the current PVE slot) and on manual dispatch.
- Same verification bar for every image: SSH up + `systemctl is-system-running` ∈ {running, degraded} + `systemctl --failed` empty.
- Per-image escape hatch: optional overlay (Dockerfile context) and optional `verify.sh` run over SSH after the common bar. PVE's current checks move behind this hook, unchanged in substance.
- x86_64 legs on `ubuntu-latest`; arm64 leg (`ha-assist`) on `ubuntu-24.04-arm` with edk2.

**Non-Goals:**
- No functional tests beyond the boot bar in the common path (no HTTP checks, no service-specific assertions except via per-image `verify.sh`).
- No gating of PRs, pushes, or the build workflow. Weekly signal only.
- No images outside `ghcr.io/kevindurb/*` (no upstream images), and no images that cannot boot under QEMU (`m1-macbook` — Asahi boot chain).
- `dev-scripts` (scratch-based, not bootable) and `iso` (installer builder) are out of scope by construction.

## Decisions

**Decision: two workflows — a caller matrix and a reusable callee — not one matrix workflow with everything inline.**
The callee (`workflow_call`, inputs: `image`, `arch`, `runner`, `disk_gb`, `memory_mb`) keeps the boot pipeline single-sourced. The caller (`boottest.yml`) holds only the matrix: image list, per-image disk/memory overrides, arch/runner per leg. Adding an image = one matrix line, optionally a fixture dir. Alternative (matrix inside one workflow) couples schedule config to leg definitions and makes per-leg `runs-on` awkward; reusable-workflow inputs feed `runs-on: ${{ inputs.runner }}` directly.

**Decision: gate on SSH, not on the serial `login:` prompt.**
Serial getty availability varies by image (Debian enables it; Fedora atomic images are not guaranteed to). The harness boots QEMU with `-serial file:...` for debuggability, but readiness is polled by attempting SSH to `127.0.0.1:8122` (guestfwd) with batch-mode key auth for up to ~10 minutes. Fedora/Debian sshd behavior is uniform enough; serial remains a debugging artifact, not a gate.

**Decision: SSH key auth with a throwaway key pair created in the job.**
`ssh-keygen` into `$RUNNER_TEMP`, public key passed to `bootc install --root-ssh-authorized-keys`, private key used for polling and checks. Identical to the current PVE test; no new secrets.

**Decision: per-image fixtures live in `tests/boottest/<image>/`.**
- `tests/boottest/<image>/overlay/` — copied over the pulled image via a generated Dockerfile (`FROM ghcr.io/kevindurb/<image>:latest` + `COPY overlay/ /`). Used where an image cannot boot under slirp as-is (PVE: static `/etc/network/interfaces` + `hosts`).
- `tests/boottest/<image>/verify.sh` — run over SSH after the common bar passes (`ssh ... 'bash -s' < verify.sh`). PVE's `pveversion`/`zpool`/`pveproxy:8006` checks move here verbatim in substance.
- `tests/boottest/<image>/ignore-units` — optional allowlist of failed units that cannot succeed in CI (Apple SMC fan daemon, NVIDIA units with no GPU, first-boot oneshots exceeding their start timeout under emulation). Each entry carries a justifying comment. Everything else still fails the leg.
- Absence of either is fine; most images need only the common bar.
- `tests/boottest/README.md` documents the contract (fixture format, environment, how to add an image).

**Decision: the harness enables sshd; it does NOT install packages.**
The generated overlay runs `systemctl enable sshd` (falling back to `ssh.service` on Debian). If an image ships no sshd unit, the leg fails loudly with a clear message, and the fix is a per-image overlay that installs it — not a silent `dnf install` in CI, which would test a mutated image. PVE, Debian, guest (explicitly enabled), and the Fedora atomic desktops (openssh-server present, unit disabled) should all pass the enable step; this is verified by the first run, not assumed.

**Decision: `bootc install to-filesystem` onto a sparse raw disk, as today.**
`truncate` a sparse raw image (12G default; 20G for `kinoite`, `macbook`, `family-macbook`, `htpc`, `tablet`, `workstation`, `steamdeck`), GPT with 1G ESP + rest, vfat ESP + ext4 root (`-O verity`), kargs `console=tty0 console=ttyS0,115200n8`. The `--bootloader` flag is per image: `systemd` for the composefs-based Debian images (systemd-boot is only supported on the composefs backend) and `grub` for the ostree-based Fedora images (bootc rejects `systemd` there; those images ship bootupd with `/usr/lib/bootupd/updates`). After install, `podman rmi` the test image *before* booting to return several GB of disk to the runner before QEMU starts (the boot does not read container storage).

**Decision: QEMU configuration mirrors the proven PVE settings.**
x86_64: `-machine q35`, KVM if `/dev/kvm` is writable else `tcg,thread=multi`, `-cpu qemu64` (the PVE kernel does not boot with the host CPU model on some AMD hosts — keep `qemu64` for all x86_64 legs; harmless for Fedora kernels). OVMF via the 4M pflash pair with a per-run copied vars file; `qemu-xhci` default device set, disk on virtio, one slirp NIC with `hostfwd=tcp::8122-:22`. aarch64: `-machine virt`, edk2/AAVMF pflash, native `qemu-system-aarch64` (no TCG emulation of x86); the arm64 runner provides KVM.

**Decision: all legs are required; failures fail the workflow.**
No `continue-on-error`. If an image proves persistently flaky (expectation: `steamdeck` and `ha-assist` are the candidates), quarantine is a follow-up decision made with data from actual runs — not built in now. Serial log is uploaded as an artifact (`if: always()`, 7-day retention) on every leg.

**Decision: delete `pve-boottest.yml`; PVE becomes one matrix leg.**
`tests/boottest/proxmox-ve/` inherits the slirp overlay and the PVE verification block. `containers/proxmox-ve/README.md` CI reference is updated to point at `boottest.yml`. No other docs reference the one-off workflow.

## Risks / Trade-offs

- [Disk pressure on `ubuntu-latest` for 5–6 GB compressed desktop images] → sparse raw + `podman rmi` after install; desktops get 20G raw (`-m 0`, no ext4 root reservation — this is what keeps ostree's 3% `min-free-space` check satisfied); first runs validate. If a leg still hits the floor, raise the runner size rather than shrink the test.
- [Desktop images may fail under QEMU with no GPU] → boot targets `graphical.target` but llvmpipe/simpledrm generally satisfies it; monitor legs; the common bar tolerates `degraded` but not unexpected failed units — the `ignore-units` mechanism covers hardware-bound units (mbpfan, NVIDIA) with per-entry justification.
- [Fedora desktops may lack an enabled sshd (or lack openssh-server)] → enable-only overlay fails loudly; per-image overlay can add `dnf install -y openssh-server` if needed. Recorded as a first-run triage item, not pre-solved.
- [arm64 `ha-assist` is Pi-targeted; may not boot under `virt`] → included as the experimental leg; if it cannot boot, drop it from the matrix with a README note rather than contort the harness. Non-blocking for the x86_64 legs.
- [Steamdeck image is large and gamescope-oriented] → included per scope decision; expect to iterate on memory/disk; may need per-image overrides in the matrix.
- [Weekly signal is coarse — a broken image publishes before the test runs] → accepted trade-off (user chose weekly + no push gating); boot regressions surface within a week of their introduction.
- [qemu64 vs host CPU: slower TCG fallback when KVM unavailable] → acceptable; KVM is present on GitHub-hosted runners in practice.

## Open Questions

- Exact per-image `disk_gb`/`memory_mb` overrides — start with 20G/4G desktops, 12G/4G rest; adjust from first matrix run.
- Whether `ha-assist` survives under `virt` — decide keep/drop after the first arm64 leg run.
- Whether any desktop image needs a per-image failed-unit allowlist — decide from first-run data.
