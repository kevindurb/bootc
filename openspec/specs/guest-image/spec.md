# guest-image Specification

## Purpose

Defines the standard guest image built by this repository: a headless,
bootc-based Fedora image that the homelab's Proxmox VE guests boot, and that
the homelab CI pulls, boots in QEMU, and converges with Ansible. One image,
used for every service guest; per-guest identity comes from a cloud-init
seed at first boot, never from the image.

## Requirements

### Requirement: Published bootable image
The repository SHALL build `ghcr.io/kevindurb/guest` from
`containers/guest/` in CI, signed with cosign, with `latest`, dated, and
`sha` tags, and it SHALL boot to a multi-user system with working SSH.

#### Scenario: Image builds and publishes
- **WHEN** the `guest` image build runs on main or on demand
- **THEN** the image is pushed to `ghcr.io/kevindurb/guest` and signed with
  the repo's cosign key

#### Scenario: Fresh boot reaches login
- **WHEN** the image is installed to a blank disk and booted with a valid
  cloud-init NoCloud seed (SSH key, hostname)
- **THEN** the guest reaches multi-user target
- **AND** SSH accepts the seeded key without a password
- **AND** `systemctl is-system-running` reports `running` or `degraded`
  with no failed units

### Requirement: Required package set and nothing more
The image SHALL contain exactly the packages needed to be converged by
Ansible and run quadlet services: `openssh-server`, `cloud-init`, `podman`,
`tailscale`, `qemu-guest-agent`, `chrony` — on top of the stock
`fedora-bootc` base — and SHALL NOT contain application software or
per-guest configuration.

#### Scenario: Convergence-ready without network installs
- **WHEN** Ansible converges a freshly booted guest
- **THEN** no task needs to install a package to succeed
- **AND** all six packages are present and their units (where applicable)
  are enabled

#### Scenario: No enrollment state baked in
- **WHEN** the image is inspected
- **THEN** no Tailscale state, auth keys, host keys, users, or authorized
  keys are present; `tailscaled` is enabled but never authed

### Requirement: Per-clone identity via cloud-init
The image SHALL honor a NoCloud cloud-init seed for hostname, network,
and SSH authorized keys, so that N clones of one image become N distinct
guests without rebuilding.

#### Scenario: Two clones diverge correctly
- **WHEN** the same image boots twice with two different seeds (different
  hostnames and keys)
- **THEN** the two guests have distinct hostnames and accept only their
  own seeded keys

### Requirement: Image contract is machine-checkable in CI
The image SHALL pass `bootc container lint` at build time, and the image's
contract (boots, SSH works, required units enabled) SHALL be verifiable by
an external CI system without any manual step.

#### Scenario: Lint at build time
- **WHEN** the image is built
- **THEN** `bootc container lint` exits successfully

#### Scenario: External boot check
- **WHEN** an external CI pulls `ghcr.io/kevindurb/guest:latest` and boots it
  in QEMU with a cloud-init seed
- **THEN** the guest passes SSH login and service checks without any
  out-of-band access

### Requirement: Update model is bootc, not in-place mutation
The image SHALL be updatable only via `bootc upgrade` + reboot (or image
replacement at the hypervisor), with no expectation of in-place package
management at runtime.

#### Scenario: Read-only root
- **WHEN** a running guest is inspected
- **THEN** `/usr` is composed read-only from the image and package
  installation into it is not supported

### Requirement: Rootless-capable package set
The image SHALL additionally contain `shadow-utils`, `passt`, `fuse-overlayfs`, `netavark`, and `aardvark-dns` on top of the base guest package set, so that podman can run fully unprivileged (user namespace setup, unprivileged networking, container-name DNS, overlay-on-userns fallback).

#### Scenario: Unprivileged container run works
- **WHEN** the image is booted and `core` runs `podman run --rm docker.io/library/hello-world`
- **THEN** the container runs and exits 0 without root privileges

#### Scenario: Rootless DNS resolution
- **WHEN** two containers join a user-created podman network as `core`
- **THEN** they resolve each other by container name via aardvark-dns

### Requirement: Dedicated unprivileged `core` user
The image SHALL contain a `core` user with uid 1000 and gid 1000, a locked password, a home directory, and subordinate uid/gid ranges (at least 65536 entries each) in `/etc/subuid` and `/etc/subgid`. The build SHALL fail if uid or gid 1000 is already claimed in the base image.

#### Scenario: Build fails on uid collision
- **WHEN** the base image ships an account at uid or gid 1000
- **THEN** the image build fails before publishing, with a clear message naming the conflicting account

#### Scenario: uid 1000 matches the data ownership model
- **WHEN** `core` runs a container mounting host files owned by uid 1000
- **THEN** the container's root can read and write those files with no idmapped mounts

### Requirement: `core` lingers, so user units start at boot
The image SHALL enable systemd linger for `core` (a `/var/lib/systemd/linger/core` marker created at build time), so the `core` user manager starts at boot without an interactive login.

#### Scenario: Boot without login starts user services
- **WHEN** the guest boots and no session is ever opened for `core`
- **THEN** `/run/user/1000/` exists and `systemctl --user` as `core` (via `machinectl` or equivalent) shows active user services

### Requirement: No per-guest identity baked in
The rootless additions SHALL NOT introduce per-guest state: no SSH keys, no tailscale enrollment, no machine-specific config, and no password for `core`. Identity remains the cloud-init seed's responsibility at first boot.

#### Scenario: Image inspection shows no identity material
- **WHEN** the image is inspected
- **THEN** `/home/core` contains no dotfiles with machine identity, no `authorized_keys`, and `core` has a locked password (`!` in `/etc/shadow`)
