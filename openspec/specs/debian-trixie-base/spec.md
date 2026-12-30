# debian-trixie-base Specification

## Purpose
TBD - created by archiving change debian-trixie-base. Update Purpose after archive.
## Requirements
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

### Requirement: bootc/composefs boot path
The image SHALL boot through bootc with a composefs-enabled root, carrying
bootc built from source at a pinned, documented version, an ostree library at
>= 2025.3 (built from source while trixie ships only 2025.2), a dracut
initramfs with the `bootc` module for the installed kernel, and the
`/usr/lib/composefs/setup-root-conf.toml` marking the image composefs-native
(the bootc composefs backend).

#### Scenario: Install and boot via bootc
- **WHEN** the image is installed with `bootc install` and booted
- **THEN** the system reaches multi-user without manual intervention
- **AND** the composefs root is mounted read-only with `/var` writable

#### Scenario: Exactly one kernel tree
- **WHEN** the built image is inspected
- **THEN** `/usr/lib/modules` contains exactly one kernel version directory,
  matching the installed `linux-image` package

### Requirement: dpkg and apt are functional out of the box
The image SHALL preserve `/var/lib/dpkg` across the rootfs preparation so that
`dpkg -l`, `dpkg --audit`, and `apt-get update` work inside the image with no
snapshot reconstruction or external database seeding.

#### Scenario: dpkg works in the built image
- **WHEN** a shell is started in the built image
- **THEN** `dpkg -l` lists the installed package set and exits 0
- **AND** `apt-get update` resolves only trixie sources and exits 0

#### Scenario: No cross-release pinning
- **WHEN** the image's apt configuration is inspected
- **THEN** it contains no pin preferences targeting a release other than trixie
  and no suite other than trixie is enabled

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

### Requirement: Image is self-contained apart from documented external inputs
The build SHALL require only `docker.io/library/debian:trixie`, Debian package
mirrors, the bootc source tarball/git tag, and ghcr for publishing; no other
base images or private registries are required.

#### Scenario: Build inputs are enumerable
- **WHEN** the Containerfile and vendored build scripts are read
- **THEN** every external input is a public Debian or GitHub source, listed in
  the image README


### Requirement: Arm64 base is a first-class published architecture
The arm64 variant SHALL receive the same treatment as amd64: same build
quality gates (`bootc container lint`), same tag set, same cosign signing,
and the same weekly rebuild cadence. The arm64 variant exists so that
downstream images (`proxmox-ve`) can `FROM` the shared tag on arm64 hosts.

#### Scenario: arm64 manifest is pullable on arm64 hosts
- **WHEN** an arm64 host pulls `ghcr.io/kevindurb/debian-trixie:latest`
- **THEN** the registry resolves to the linux/arm64 image built by the arm64 CI leg
