# Spec Delta

## Purpose

Defines the standard guest image built by this repository: a headless,
bootc-based Fedora image that the homelab's Proxmox VE guests boot, and that
the homelab CI pulls, boots in QEMU, and converges with Ansible. One image,
used for every service guest; per-guest identity comes from a cloud-init
seed at first boot, never from the image.

## ADDED Requirements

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
