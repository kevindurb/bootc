# Tasks: guest-image

## 1. Image definition

- [x] 1.1 Create `containers/guest/Containerfile`: `FROM quay.io/fedora/fedora-bootc:44`; installs `openssh-server cloud-init podman tailscale qemu-guest-agent chrony` — verify: `podman build -t localhost/guest containers/guest` succeeds (arm64 locally; amd64 via CI)
- [x] 1.2 Enable `cloud-init.target`, `sshd.service`, `tailscaled.service`, `chronyd.service`, `qemu-guest-agent.service`; do NOT `tailscale up` — verify: `systemctl list-unit-files` shows all enabled (fedora-bootc presets enable the four cloud-init service units; enabling `cloud-init.target` covers first-boot identity)
- [x] 1.3 Confirm no users/keys baked in; no root authorized_keys; `/var/lib/tailscale` empty — verify: image inspection finds none (checked in container)
- [x] 1.4 `bootc container lint` passes in the build — verify: build output "Checks passed: 14"
- [x] 1.5 Write `containers/guest/README.md`: purpose, build command, tag/push story, accepted risks, CI-as-verifier pointer — done

## 2. Build pipeline

- [x] 2.1 Add `guest` to the `changes` path filter in `.github/workflows/build.yml`
- [x] 2.2 Add `guest` job to `.github/workflows/build.yml` via `reusable-build.yml` (amd64) — untested end-to-end until pushed to main (push triggers the build)
- [ ] 2.3 Confirm cosign signature for the `guest` tags in a real CI run — blocked on merge to main; verify with `cosign verify --key cosign.pub ghcr.io/kevindurb/guest:latest`
- [x] 2.4 Add the `guest` row to the image table in the repo `README.md`

## 3. Boot verification (manual, once)

- [ ] 3.1–3.3 BLOCKED locally (no KVM on this macOS host; podman VM disk full at 2 GB free; image smoke-built natively arm64 and lint clean only). Must run on a Linux host or via CI: install to raw disk (`bootc install to-filesystem`), boot under QEMU/OVMF with a NoCloud seed, SSH in, verify `is-system-running`, enabled units, `tailscale status` = logged out; record result in README. Note: local attempt confirmed `/dev/loop*` in the podman VM cannot register partitions (`sfdisk` → EINVAL), so the local path is a two-raw-disk layout (ESP + ext4/verity root) if retried.

## 4. Hand-off to homelab

- [ ] 4.1 Point `ci-tested-playbooks` at `ghcr.io/kevindurb/guest:latest` once published — blocked on 2/3 (merge to main)
