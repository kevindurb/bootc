# Proposal

## Why

The `family-macbook` image has failed to build since 2026-12-02: Fedora 44 moved to kernel 7.3.6, which changed `struct hda_codec.jacktbl` from a `struct snd_array` to a linked list. The out-of-tree `snd-hda-macbookpro` driver (built from `davidjo/snd_hda_macbookpro@master` by `containers/family-macbook/scripts/install-audio-driver.sh`) no longer compiles against it (`'codec->jacktbl' is a pointer`). Upstream has not merged a fix yet (issue #241; open fix PRs #238, #250, #256), so the build cannot wait for a release.

## What Changes

- Patch the out-of-tree driver source at build time with the kernel-7.3 jack-table fix from upstream PR #238 (commits `cdb49479` / the linked-list hunk), downloaded as a pinned, sha256-verified patch and applied to the freshly cloned tree before `install.cirrus.driver.sh` runs.
  - Feature-detected via `jacktbl_last` in the kernel headers (not a version check), so it is safe for backports and keeps the pre-7.3 code path.
- Use `patch -N` semantics so the step is a no-op (and never fails the build twice for the same reason) once upstream merges the fix and it flows into the cloned master.
- No change to the resulting image's contents beyond the driver building correctly: same CS8409 codec, same install path, same services.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. Build tooling only; no spec-level behavior changes (`skip_specs: true`).

## Impact

- `containers/family-macbook/scripts/install-audio-driver.sh` — fetch + apply a pinned patch between `git clone` and `install.cirrus.driver.sh`.
- `family-macbook` image builds and publishes again; the build still compiles the driver against the `kinoite:latest`-pinned kernel, so it picks up future kernel changes and rebuilds (this failure mode will recur with future kernel API moves — that is inherent to an out-of-tree module).
- Supply chain: adds one new fetched artifact (the patch), pinned by URL + sha256 (`3f63ca74a42d7bec219bac347145e819f2dfb9d5a52ddd9b394cda5eabf979e0`), matching the repo's existing pattern (steamdeck RPM, forgejo-runner binary).
- Follow-up: once upstream merges the fix and cuts a release, drop the patch step (the `patch -N` behavior makes this a removal, not a rewrite).
