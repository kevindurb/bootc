## 1. Fixtures and docs

- [x] 1.1 Create `tests/boottest/proxmox-ve/overlay/` with the slirp `interfaces` and `hosts` files moved out of the current `pve-boottest.yml` inline heredocs (interfaces: `enp0s2` static 10.0.2.15/24 gw 10.0.2.2; hosts: `127.0.0.1 localhost`, `10.0.2.15 pve`)
- [x] 1.2 Create `tests/boottest/proxmox-ve/verify.sh` from the inline SSH check in `pve-boottest.yml`: `systemctl is-system-running` ∈ running|degraded, no failed units, `uname -r` matches `pve`, `pveversion`, `ip -o link show enp0s2`, `modprobe zfs` + `zpool --version`, pve-cluster services active, HTTPS 200 from `:8006`
- [x] 1.3 Create `tests/boottest/README.md` documenting the fixture contract: `overlay/` semantics, `verify.sh` contract (runs over SSH after the common bar, non-zero exit fails the leg), how to add an image (matrix line + optional fixtures)

## 2. Reusable workflow

- [x] 2.1 Create `.github/workflows/reusable-boottest.yml` with `workflow_call` inputs: `image` (required), `runner` (default `ubuntu-latest`), `arch` (`x86_64`|`arm64`), `disk_gb` (default 12), `memory_mb` (default 4096)
- [x] 2.2 Implement dependency install per arch (x86_64: `qemu-system-x86 ovmf`; arm64: `qemu-system-arm qemu-efi-aarch64`) plus common deps (`podman buildah qemu-utils e2fsprogs dosfstools util-linux openssh-client`)
- [x] 2.3 Checkout repo; log into ghcr.io with `GITHUB_TOKEN`; generate throwaway ed25519 keypair into `$RUNNER_TEMP`
- [x] 2.4 Build the test image: generated Dockerfile `FROM ghcr.io/kevindurb/<image>:latest` + `COPY overlay/ /` when present + enable sshd (`systemctl enable sshd.service`, fallback `ssh.service`; fail loudly if neither exists, naming the missing unit)
- [x] 2.5 Install to a sparse raw disk: GPT (1G ESP + rest), vfat ESP, ext4 `-O verity` root, `bootc install to-filesystem --root-ssh-authorized-keys --karg console=tty0 --karg console=ttyS0,115200n8 --bootloader <systemd|grub>` (systemd for composefs Debian images, grub for ostree Fedora images; per-image matrix default `systemd`)
- [x] 2.6 `podman rmi` the test image before boot to free disk, then boot QEMU: x86_64 → q35 + `-accel kvm`/`tcg` fallback + `-cpu qemu64` + OVMF pflash (4M pair); arm64 → `-machine virt` + AAVMF pflash; both with slirp NIC `hostfwd=tcp::8122-:22`, serial to file, `-daemonize`
- [x] 2.7 Poll SSH on 127.0.0.1:8122 (BatchMode, key auth, with per-attempt timeout) for up to ~10 minutes; on timeout fail and dump `tail -300` of the serial log
- [x] 2.8 Common bar: `systemctl is-system-running` ∈ {running, degraded}; `systemctl --failed --no-legend` empty
- [x] 2.9 Run `tests/boottest/<image>/verify.sh` over SSH when present
- [x] 2.10 Always upload serial log as artifact (`if: always()`, `retention-days: 7`); poweroff guest best-effort

## 3. Scheduled matrix workflow

- [x] 3.1 Create `.github/workflows/boottest.yml`: `schedule` cron `30 10 * * 0` + `workflow_dispatch`; matrix over the 11 in-scope legs with per-leg `runner`, `arch`, `disk_gb` (desktops 20G), `memory_mb`; each leg `uses: ./.github/workflows/reusable-boottest.yml` with `secrets: inherit`
- [x] 3.2 x86_64 legs on `ubuntu-latest`: debian-trixie, proxmox-ve, guest, kinoite, macbook, family-macbook, htpc, tablet, workstation, steamdeck; arm64 leg `ha-assist` on `ubuntu-24.04-arm`
- [x] 3.3 No `continue-on-error` anywhere; workflow fails if any leg fails

## 4. Cleanup and references

- [x] 4.1 Delete `.github/workflows/pve-boottest.yml`
- [x] 4.2 Update `containers/proxmox-ve/README.md` CI section to reference `boottest.yml` and the fixture layout instead of `pve-boottest.yml`
- [x] 4.3 Sanity-check remaining references to `pve-boottest` (`grep -ri pve-boottest`) and update or remove

## 5. Validation

- [x] 5.1 Lint workflow YAML (e.g. `actionlint` if available, else parse both workflows with a YAML parser) and `bash -n` on `verify.sh`
- [x] 5.2 `openspec validate boottest-all-images`
- [x] 5.3 After merge to `main`, dispatch `boottest.yml` manually and triage first-run failures (expected suspects: desktop sshd state, disk headroom, ha-assist under `virt`, steamdeck); record any per-image overrides or allowlists as follow-ups — do not silently weaken the common bar
