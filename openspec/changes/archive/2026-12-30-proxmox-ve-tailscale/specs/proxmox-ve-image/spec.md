# Spec Delta

## ADDED Requirements

### Requirement: Tailscale client from the official repository
The image SHALL install the Tailscale client from Tailscale's official apt repository (`pkgs.tailscale.com`, `sid` suite), with the repository key verified at build time, and SHALL enable `tailscaled.service` so it starts on boot. The image SHALL NOT bake in a tailnet auth key or join a tailnet automatically; enrollment is performed by the operator at deploy time.

#### Scenario: Tailscale installed from official repo
- **WHEN** the image is built
- **THEN** `tailscale` and `tailscaled` come from `pkgs.tailscale.com` (not the Debian archive), verified against the pinned repository key
- **AND** `apt-cache policy tailscale` shows the Tailscale repository as the candidate source

#### Scenario: Daemon enabled but not enrolled
- **WHEN** the booted system reaches multi-user target
- **THEN** `tailscaled.service` is active
- **AND** the node is not a member of any tailnet until the operator runs `tailscale up`
