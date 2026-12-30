# Design

## Context

See proposal.md - Why. The failing step is `RUN bash /tmp/install-audio-driver.sh` in `containers/family-macbook/Containerfile`. The script clones `davidjo/snd_hda_macbookpro` (unpinned master), then runs `install.cirrus.driver.sh -k <kernel>`, which compiles a patched CS8409 codec against `kernel-devel-<running build kernel>`. The clone happens at image-build time in CI (Ubuntu runner, `linux/amd64`), so any fix must work non-interactively inside the buildah build container.

Verified against current upstream master (cloned 2026-12-17): `git apply --check` of the PR #238 linked-list hunk succeeds on an unmodified checkout.

## Goals / Non-Goals

**Goals:**
- `install-audio-driver.sh` produces a compiling driver against kernel 7.3.6+ while remaining correct on older kernels.
- No new mutable-network trust decisions beyond what the script already makes (it already clones unpinned master over HTTPS).
- Drop-in removal once upstream merges the fix.

**Non-Goals:**
- Pinning or vendoring the driver clone itself (pre-existing exposure, unchanged by this fix).
- Taking kernel 7.3 support from any other downstream source (e.g. Omarchy's DKMS package).
- Fixing the `crtimeout`-style UX: no change to what the image ships beyond a working driver.
- Runtime fallback: the module is built at image build time; there is no on-device build path.

## Decisions

**Fetch a pinned single-commit patch at build time; do not clone a PR branch.**
`git clone --depth 1` + `git fetch origin refs/pull/238/head` would work but tracks a mutable PR ref; a force-push between now and whenever the image rebuilds would silently change what we compile. Instead, fetch the immutable commit patch and verify it:

```
curl -fSL --retry 3 -o /tmp/jacktbl-7.3.patch \
  https://github.com/davidjo/snd_hda_macbookpro/commit/cdb49479dd5449bd87b5d0f80524121642b7be9c.patch
echo "3f63ca74a42d7bec219bac347145e819f2dfb9d5a52ddd9b394cda5eabf979e0  /tmp/jacktbl-7.3.patch" | sha256sum -c -
```

This matches the repo's existing artifact-pinning pattern (steamdeck RPM, forgejo-runner binary).

**Apply via `git apply` with a reverse-check fallback, not bare `patch -N`.**
The clone is a git repo, so use `git apply --check` → apply, else `git apply --reverse --check` → treat as already applied (upstream merged) and skip, else fail the build loudly. GNU `patch -N` was rejected: it exits non-zero when all hunks are already applied, which would abort the build exactly when upstream has merged the fix. A malformed or unapplyable patch (upstream drift) fails the build loudly, which is the desired failure mode.

**Only commit `cdb49479` of PR #238, not the PR as a whole.**
The other commit in #238 strips Debian `+` suffixes from `uname -r`; irrelevant for Fedora (`7.3.6-200.fc44` → `cut -d- -f1` → `7.3.6`). Keeping the carried surface minimal reduces rebase pain. #251-style alternatives were not needed: #238 was chosen over #256 because it feature-detects via `jacktbl_last` (safe against backports and keeps the pre-7.3 path) and was build-tested on both 7.3.5 and 7.3.6; #256 assumes the new layout unconditionally and has a first-insert NULL `jacktbl_last` edge case. #250 is iMac-specific and out of scope.

**Leave `install.cirrus.driver.sh` itself untouched.**
The patch touches only `patch_cirrus/cirrus_apple.h` and `makefiles/Makefile_cirrus`. No changes to driver invocation, installow, signing, or `depmod` handling.

## Risks / Trade-offs

- [Upstream merges the fix and later *refactors* the same lines] → the reverse-check fails and the build fails loudly; recovery is deleting the block. Acceptable: a red build that points at a known file beats a silently diverging fork.
- [sha256 pin rots / patch URL goes away] → GitHub commit-patch URLs are stable for existing SHAs; if the repo were force-pushed or deleted, the build fails loudly at the `sha256sum -c` step.
- [Driver still breaks on the *next* kernel API change] → Inherent to out-of-tree modules; this change fixes 7.3.6 only. The build staying red on a future kernel is the correct signal to do the same exercise again.
- [Patch authorship/IP] → Patch is from the upstream project's own PR, GPL-2.0, applied to code it is designed to patch; no new licensing surface.
- [Headphones/untested paths] → The carried fix's author notes headphone plug/unplug untested; our hardware is a MacBook Pro with the same CS8409 + the repo's existing support path, so risk is unchanged from pre-7.3 behavior.

## Migration Plan

No migration. Next image build after merge either compiles (success) or fails loudly at the patch step with a clear error. Rollback is reverting the commit. The change to the published image is a working `snd-hda-macbookpro` module on kernel 7.3.6+.

## Open Questions

None.
