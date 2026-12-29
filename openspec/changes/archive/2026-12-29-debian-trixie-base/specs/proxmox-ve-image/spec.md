## MODIFIED Requirements

### Requirement: Image builds from this repository
The image SHALL be buildable from a Containerfile in this repository using the documented build steps, FROM the `ghcr.io/kevindurb/debian-trixie` base built from this same repository (not the bootcrew debian-bootc image), and SHALL pass `bootc container lint`.

#### Scenario: Clean build succeeds
- **WHEN** a builder runs the documented build command on a clean checkout
- **THEN** the image builds without network or pinning surprises and `bootc container lint` exits successfully

### Requirement: Accepted-risk posture is documented
The image SHALL document its known limitations: a single-release Debian trixie base (no sid/trixie skew; PVE's trixie packages are the same release as the base), no Secure Boot, rollback limited to node-local state (never cluster/pmxcfs state), and a non-production support status.

#### Scenario: Operator reads the image docs
- **WHEN** an operator reads the image documentation in this repository
- **THEN** the accepted risks and their consequences are stated explicitly, and no stale sid/trixie skew risk remains documented
