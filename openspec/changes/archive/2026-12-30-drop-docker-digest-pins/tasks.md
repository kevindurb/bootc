# Tasks

## 1. Drop the digest pin

- [x] 1.1 Edit `containers/ci-runner/Containerfile`: change `FROM quay.io/fedora/fedora-bootc:44@sha256:889c186a70ef44881d950936a5096c353a3700f909579d436a796deeadbc8ef2` to `FROM quay.io/fedora/fedora-bootc:44`. Verify with `grep -n '^FROM' containers/ci-runner/Containerfile` showing no digest, and `grep -rn 'FROM.*@sha256:' containers/` returning no matches.

## 2. Stop Renovate re-pinning

- [x] 2.1 Add `"pinDigests": false` to `.github/renovate.json` (top-level, alongside `extends`). Verify the file is valid JSON and the key is present.
- [x] 2.2 Confirm no other digest pins remain anywhere in the repo: `grep -rn '@sha256:' --exclude-dir=.git .` returns only artifact checksums and cosign/skopeo runtime digest resolution (steamdeck RPM, forgejo-runner binary, `build-runner-disk.yml`), none of which are `FROM`/base-image pins.

## 3. Verify the build

- [x] 3.1 Commit on a branch, push, and confirm the `ci-runner / Build and push image` job goes green in the resulting Build workflow run (previously failing with `manifest unknown`). Verify the pushed `ghcr.io/kevindurb/ci-runner:latest` digest is cosign-signed per the existing workflow.
- [x] 3.2 Close Renovate PR #71 ("Update quay.io/fedora/fedora-bootc:44 Docker digest") as obsolete once this lands (Renovate may auto-close it).

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Leave `family-macbook` alone (kernel 7.3.6 / `snd_hda_macbookpro` breakage is tracked separately).
