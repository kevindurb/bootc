## MODIFIED Requirements

### Requirement: Image builds from this repository
The image SHALL be buildable from a Containerfile in this repository using the documented build steps, for both `linux/amd64` and `linux/arm64`, FROM the `ghcr.io/kevindurb/debian-trixie` base built from this same repository (not the bootcrew debian-bootc image), and SHALL pass `bootc container lint`. The arm64 build SHALL consume the same `pve-no-subscription` trixie repository as the amd64 build (the repository publishes an `arm64` component set) and SHALL install the arm64 Proxmox kernel (`proxmox-kernel-*-pve`, currently one revision behind amd64).

#### Scenario: Clean build succeeds
- **WHEN** a builder runs the documented build command on a clean checkout
- **THEN** the image builds without network or pinning surprises and `bootc container lint` exits successfully

#### Scenario: arm64 clean build succeeds natively
- **WHEN** a builder runs the documented build command for `linux/arm64` on an arm64 host
- **THEN** the image builds against the arm64 `pve-no-subscription` package index, installs the arm64 `proxmox-kernel-*-pve`, and `bootc container lint` exits successfully
