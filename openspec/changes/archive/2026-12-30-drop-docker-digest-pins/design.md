# Design

## Context

See proposal.md for motivation. Current state: `containers/ci-runner/Containerfile:1` pins `quay.io/fedora/fedora-bootc:44` by digest; the pinned digest (`889c186...`) returns `manifest unknown` from quay.io, as did its predecessor (`830ad08...`). Every other image in the repo (`ha-assist`, `kinoite` consumers, `steamdeck`, etc.) builds off a moving tag. Fedora's quay.io GC removes old `fedora-bootc:44` manifests in days, so a pin has a built-in expiry date.

## Goals / Non-Goals

**Goals:**
- `ci-runner` builds and pushes successfully again.
- Renovate can never re-introduce a Docker digest pin.

**Non-Goals:**
- Changing the base distro, tag (`44`), or registry.
- Any change to other images or to the family-macbook audio-driver failure.
- Verification tooling beyond what already exists (build itself is the check).

## Decisions

**Build off the `44` tag; do not replace the pin with a different digest.**
A digest pin on `fedora-bootc:44` is self-defeating: the tag is republished frequently and superseded manifests are deleted, so the pinned reference is guaranteed to 404 within days-to-weeks (observed twice already). Alternatives considered:
- Merge Renovate #71 and keep pinning: fixes today, breaks again on the next GC cycle. Rejected.
- Mirror the base image to ghcr.io and pin that: adds a mirror dependency and a sync job for zero practical gain; ghcr.io tags under our namespace are ours to keep, but the mirror still goes stale against Fedora updates, and anyone building outside CI silently uses it. Rejected for now; revisit only if reproducible-base-image requirements appear.
- Drop the pin (chosen): identical posture to the rest of the repo.

**Set `"pinDigests": false` in `.github/renovate.json` instead of relying on defaults.**
Renovate only maintains pins that exist; removing the pin stops the recurring PRs. Adding the explicit flag protects against a future config preset enabling pinning globally (or for Docker specifically) and documents the intent. Alternative — a `packageRules` disabling pinning only for `dockerfile`/`docker-compose` managers — is more surgical but unnecessary: no other digest pins exist in the repo to protect, and a global `false` matches the repo's universal use of moving tags.

**Leave remaining SHA-256 usages alone.**
Artifact checksums (steamdeck RPM, forgejo-runner binary) and runtime cosign/skopeo digest resolution in `build-runner-disk.yml` are unrelated to base-image pinning and stay as-is.

## Risks / Trade-offs

- [Base image is no longer byte-reproducible] → Accepted. The pin was already non-functional; tags are the repo-wide convention, and `44` moves with Fedora's rebuilds, which is what we want for a CI runner.
- [A bad upstream `fedora-bootc:44` publish breaks the next build] → Same exposure every other image already carries; Renovate's weekly schedule plus CI on push will surface it, and rollback is reverting to a tag that Fedora still hosts.
- [Renovate PR #71 (digest bump) lingers open and confuses] → Close it on merge (Renovate also auto-closes it once the pin is gone).

## Open Questions

None.
