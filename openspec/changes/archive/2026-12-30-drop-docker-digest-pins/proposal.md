# Proposal

## Why

The `ci-runner` image pins its base image to `quay.io/fedora/fedora-bootc:44` by digest, and Fedora garbage-collects old `fedora-bootc:44` manifests from quay.io faster than the pin can survive. The build has been failing since at least 2026-11-29 because the pinned digest no longer exists (`manifest unknown`, verified 404 on both `830ad08...` and `889c186...`). Renovate keeps re-proposing digest bumps (#70 merged 2026-12-11, #71 open), which papers over the rot for a week or two at a time without fixing it.

## What Changes

- Drop the `@sha256:...` digest pin from the `FROM` line in `containers/ci-runner/Containerfile`; build against the moving `quay.io/fedora/fedora-bootc:44` tag, matching every other image in this repo.
- Add explicit `"pinDigests": false` to `.github/renovate.json` so Renovate cannot re-introduce digest pins (neither for Docker images nor otherwise), regardless of future preset defaults.
- No other digest pins exist in the repo (verified by sweep for `@sha256:` across Containerfiles, workflows, and configs). The SHA-256 usages that remain are release-artifact checksums (steamdeck RPM, forgejo-runner binary) and runtime cosign/skopeo verification, which are unrelated and stay.
- family-macbook is explicitly out of scope (its failure is the kernel 7.3.6 / `snd_hda_macbookpro` incompatibility, handled separately).

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. This change has no spec-level behavior; it is CI/build tooling only (`skip_specs: true`).

## Impact

- `containers/ci-runner/Containerfile` — `FROM` line only.
- `.github/renovate.json` — one new key.
- `ci-runner` build in `.github/workflows/build.yml` returns to green once `main` rebuilds; open Renovate PR #71 (digest bump) becomes obsolete and should be closed (Renovate will auto-close it once the pin is gone).
- Trade-off: base image is no longer byte-reproducible. Accepted — the pin was already broken in practice, and every other image in this repo builds off a moving tag. Fedora's manifest GC makes a durable digest pin impossible.
- No impact on image contents, tags pushed, signing, or the disk-image pipeline (`build-runner-disk.yml` resolves digests at runtime from the registry).
