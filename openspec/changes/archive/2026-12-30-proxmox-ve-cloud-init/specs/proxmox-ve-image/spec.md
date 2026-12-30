# Spec Delta

## ADDED Requirements

### Requirement: Cloud-init first-boot provisioning
The image SHALL ship cloud-init configured to run at first boot with the NoCloud datasource only, so an operator-supplied seed (CIDATA ISO, kernel arguments, or `/var/lib/cloud/seed/nocloud`) can set the host's hostname, users, SSH authorized keys, network configuration, and `/etc/hosts` entries. The image SHALL NOT ship any bridge or external network configuration: `/etc/network/interfaces` carries only loopback and a `source` line for `interfaces.d/`. Provisioning with a seed is REQUIRED: booting without one is unsupported and yields no network configuration (cloud-init applies none, and the stock DHCP fallback cannot complete inside this image). No instance-specific identity (hostname-specific hosts entries, keys, passwords) SHALL be baked into the image.

#### Scenario: Seed with identity is applied on first boot
- **WHEN** the image is installed to disk and booted with a NoCloud seed providing a hostname, a user with an SSH authorized key, and an `/etc/hosts` entry mapping that hostname to the node's address
- **THEN** the system comes up with that hostname, the user can authenticate with the seeded key, and `getent hosts $(hostname)` resolves to the seeded address, without any image rebuild

#### Scenario: No seed attached
- **WHEN** the image is booted without a seed
- **THEN** cloud-init finds no datasource and applies no network configuration; the boot is not guaranteed to complete (the stock DHCP fallback cannot lease under this image's AppArmor policy), and the configuration is unsupported; the operator must attach a seed or provide network configuration out of band

#### Scenario: Seed provides network configuration
- **WHEN** the NoCloud seed carries `network-config`
- **THEN** cloud-init renders it with the ENI (ifupdown) renderer into `/etc/network/interfaces.d/50-cloud-init` (no extension), and ifupdown2 applies it on boot; `vmbr0` is defined exactly once (by the seed), and the rendered file is the only bridge definition on the system

#### Scenario: Seed provides identity but no network configuration
- **WHEN** the NoCloud seed carries `network-config` with `config: disabled`
- **THEN** cloud-init applies no network configuration, no DHCP fallback is attempted, `/etc/network/interfaces.d/` stays empty (or untouched), and networking is whatever the operator configured out of band

#### Scenario: Seed absent but system previously provisioned
- **WHEN** a host previously provisioned from a seed boots again with the seed detached
- **THEN** the identity applied on first boot persists (state lives under `/var/lib/cloud`) and cloud-init does not re-apply identity; the boot is still in the unsupported no-seed state described above (no network configuration; the DHCP fallback may stall networking), so keeping the seed attached — or removing the stale `interfaces.d/50-cloud-init` stanza — is the operator's responsibility
