# Spec Delta

## ADDED Requirements

### Requirement: Cloud-init first-boot provisioning
The image SHALL ship cloud-init configured to run at first boot with the NoCloud datasource only, so an operator-supplied seed (CIDATA ISO or `ds=nocloud` kernel arguments) can set the host's hostname, users, and SSH authorized keys, and optionally its network configuration. When no seed is attached the image SHALL boot exactly as before, with cloud-init self-disabling without probing external metadata services. No instance-specific identity (hostname, keys, passwords) SHALL be baked into the image.

#### Scenario: Seed with identity is applied on first boot
- **WHEN** the image is installed to disk and booted with a NoCloud seed providing a hostname and a user with an SSH authorized key
- **THEN** the system comes up with that hostname and the user can authenticate with the seeded key, without any image rebuild

#### Scenario: No seed attached
- **WHEN** the image is booted without a NoCloud seed
- **THEN** cloud-init finds no datasource, disables itself, does not issue network probes to metadata endpoints, and the system reaches multi-user with the image's default identity and networking unchanged

#### Scenario: Seed provides network configuration
- **WHEN** the NoCloud seed carries `network-config`
- **THEN** cloud-init renders it with the ENI (ifupdown) renderer into `/etc/network/interfaces.d/`, and ifupdown2 applies it on boot alongside the shipped `/etc/network/interfaces`

#### Scenario: Seed absent but system previously provisioned
- **WHEN** a host previously provisioned from a seed boots again with the seed detached
- **THEN** the identity applied on first boot persists (state lives under `/var/lib/cloud`) and cloud-init does not reset or re-probe it
