## MODIFIED Requirements

### Requirement: Debian trixie base builds from this repository
The `containers/debian-trixie` image SHALL be buildable from a Containerfile in
this repository from the official `docker.io/library/debian:trixie` base, for
both `linux/amd64` and `linux/arm64`, and SHALL pass `bootc container lint`
on both architectures. Where the Debian archive requires arch-conditional
package selection (e.g. `linux-image-generic` on amd64 vs `linux-image-arm64`
on arm64), the Containerfile SHALL select by build architecture, not by a
docker `--platform` re-pin.

#### Scenario: Clean build succeeds
- **WHEN** a builder runs the documented build command on a clean checkout
- **THEN** the image builds without fetching any Debian suite other than trixie
- **AND** `bootc container lint` exits successfully

#### Scenario: arm64 build succeeds natively
- **WHEN** the documented build command runs with `linux/arm64` as the target platform on an arm64 host
- **THEN** the image builds without emulation and without amd64-only packages
- **AND** `dpkg-architecture` reports the native architecture

### Requirement: Base tracks Debian trixie stable
The image SHALL be based on `debian:trixie` (Debian 13 stable), rebuilt on a
weekly schedule via the repository's existing CI, and published to
`ghcr.io/kevindurb/debian-trixie` with `latest`, dated, and `sha` tags as a
multi-arch manifest list covering `linux/amd64` and `linux/arm64`, signed
with the repository's existing cosign key.

#### Scenario: Weekly rebuild refreshes the base
- **WHEN** the scheduled CI build runs
- **THEN** `ghcr.io/kevindurb/debian-trixie:latest` is rebuilt from current
  trixie for both architectures and re-signed

#### Scenario: PVE packages install without downgrades
- **WHEN** the PVE packages (from `pve-no-subscription`, trixie) are installed
  on the base
- **THEN** apt resolves them without downgrades or pin priorities above 1000
- **AND** the arm64 resolution succeeds against the arm64 `pve-no-subscription`
  package index

## ADDED Requirements

### Requirement: Arm64 base is a first-class published architecture
The arm64 variant SHALL receive the same treatment as amd64: same build
quality gates (`bootc container lint`), same tag set, same cosign signing,
and the same weekly rebuild cadence. The arm64 variant exists so that
downstream images (`proxmox-ve`) can `FROM` the shared tag on arm64 hosts.

#### Scenario: arm64 manifest is pullable on arm64 hosts
- **WHEN** an arm64 host pulls `ghcr.io/kevindurb/debian-trixie:latest`
- **THEN** the registry resolves to the linux/arm64 image built by the arm64 CI leg
