# multi-arch-publish Specification

## Purpose
How this repository publishes images that target more than one architecture: shared tags as manifest lists, native per-arch builds, and single-arch images keeping the direct-tag path.

## Requirements

### Requirement: Multi-arch images publish as manifest lists on shared tags
Any image built for more than one architecture SHALL be published to its
canonical repository under the shared tags (`latest`, dated `YYYY.MM.DD`, and
`sha`) as OCI multi-arch manifest lists, one entry per built architecture.
Consumers pulling a shared tag SHALL transparently receive the image for
their platform; existing single-arch (linux/amd64) consumers SHALL continue
to work unchanged.

#### Scenario: arm64 consumer pulls the shared tag
- **WHEN** an arm64 host pulls `ghcr.io/kevindurb/<image>:latest`
- **THEN** the registry resolves the manifest list to the linux/arm64 image
- **AND** `podman inspect` / `image inspect` reports `linux/arm64`

#### Scenario: amd64 consumer is unaffected
- **WHEN** an existing amd64 host pulls `ghcr.io/kevindurb/<image>:latest`
- **THEN** it receives exactly the image it would have received before
  multi-arch publishing was introduced

#### Scenario: arm64 intermediate tags remain available
- **WHEN** a maintainer inspects the repository after a multi-arch publish
- **THEN** the per-architecture intermediate tags (e.g. `latest-arm64`,
  `<sha>-arm64`) exist alongside the shared tags for debugging and pinning

### Requirement: Each architecture builds natively
Each architecture of a multi-arch image SHALL be built on a native runner of
that architecture (`ubuntu-latest` for linux/amd64, `ubuntu-24.04-arm` for
linux/arm64), never under emulation. Each per-arch build SHALL use its own
cache tag; architectures SHALL NOT share a build cache tag.

#### Scenario: arm64 build runs on an arm64 runner
- **WHEN** the multi-arch build workflow runs for an image
- **THEN** the linux/arm64 leg runs on `ubuntu-24.04-arm`
- **AND** its cache references `buildcache-<image>-arm64`, never
  `buildcache-<image>` or `buildcache-<image>-amd64`

### Requirement: Shared tags are assembled and signed as one manifest
The shared tags SHALL be assembled from the per-arch builds only after both
per-arch builds and pushes succeed, and the repository's cosign key SHALL
sign the assembled manifest-list digest, so that `cosign verify` against a
shared tag succeeds for the multi-arch artifact.

#### Scenario: Sign after assembly
- **WHEN** a multi-arch publish completes
- **THEN** `cosign verify ghcr.io/kevindurb/<image>:latest` succeeds
- **AND** the signature covers the manifest list digest, not any single
  per-arch image digest

#### Scenario: Per-arch failure blocks the shared tag
- **WHEN** one architecture's build or push fails
- **THEN** the shared tag is not updated to a partial manifest list
- **AND** the previously published shared tag remains valid

### Requirement: Single-arch images keep the existing publish path
Images built for a single architecture SHALL keep the existing direct-tag
publish behavior (no manifest indirection, no intermediate tags).

#### Scenario: Single-arch image publishes directly
- **WHEN** an image configured with a single architecture is built and pushed
- **THEN** its tags point at the image manifest directly, as before
  multi-arch publishing existed
