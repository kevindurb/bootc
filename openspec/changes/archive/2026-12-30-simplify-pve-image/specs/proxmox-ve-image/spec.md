## MODIFIED Requirements

### Requirement: PVE-native networking
The image SHALL use ifupdown2 with `/etc/network/interfaces`, replacing the base image's netplan/systemd-networkd stack. The image SHALL NOT ship any external-interface or bridge configuration: `/etc/network/interfaces` carries loopback only plus a `source` line for `/etc/network/interfaces.d/`. Node network configuration (including `vmbr0`) SHALL be supplied at provisioning time — typically via a NoCloud seed rendered by cloud-init, or by the operator — and SHALL be defined exactly once.

#### Scenario: Seed-provided bridge
- **WHEN** the host is provisioned with a NoCloud seed whose `network-config` defines `vmbr0`
- **THEN** cloud-init renders the stanzas into `/etc/network/interfaces.d/`, ifupdown2 applies them on boot, and `vmbr0` is manageable through PVE's network tooling

#### Scenario: Fresh boot with no bridge in the image
- **WHEN** the image is installed and booted without network provisioning
- **THEN** `/etc/network/interfaces` defines only loopback and the `interfaces.d` source line, no bridge exists, and no external interface is configured by the image
