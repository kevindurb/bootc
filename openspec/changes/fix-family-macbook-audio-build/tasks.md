# Tasks

## 1. Patch the audio driver build

- [x] 1.1 In `containers/family-macbook/scripts/install-audio-driver.sh`, after the existing `git clone` of `davidjo/snd_hda_macbookpro` and before `install.cirrus.driver.sh` is invoked, download `https://github.com/davidjo/snd_hda_macbookpro/commit/cdb49479dd5449bd87b5d0f80524121642b7be9c.patch` with `curl -fSL --retry 3`, verify it with `echo "3f63ca74a42d7bec219bac347145e819f2dfb9d5a52ddd9b394cda5eabf979e0  <file>" | sha256sum -c -`, and apply it via `git apply` with a `--reverse --check` fallback that skips cleanly once upstream merges (hard error otherwise). Verify: the script contains the fetch + verify + apply steps in that order, the sha256 matches the value above, and `bash -n` passes on the script.
- [x] 1.2 The block above the fetch names the upstream PR (`davidjo/snd_hda_macbookpro#238`), the carried commit (`cdb4947`), and that the block should be deleted once upstream merges it. Verify: comment present and accurate.
- [x] 1.3 Simulated the steps locally against a fresh clone: forward-apply path applies the patch cleanly, sha256 matches, and the already-applied tree exits through the skip path without touching the tree. Verify: both branches of the if/elif behave as designed.

## 2. Verify end to end

- [ ] 2.1 Merge to `main` (via PR) and confirm the `family-macbook / Build and push image` job in the resulting Build workflow run goes green (previously failing with `'codec->jacktbl' is a pointer`). Verify: the run URL shows success and the pushed `ghcr.io/kevindurb/family-macbook:latest` digest is cosign-signed per the workflow.
- [ ] 2.2 Confirm the pushed image actually contains the module: inspect the image (e.g. `podman run --rm <image> find /usr/lib/modules -name 'snd-hda-codec-cs8409.ko*'`) and check the module exists for the running kernel's modules dir baked into the image. Verify: module file listed.

## Workflow follow-up

- Archive the change after the project's review requirements are satisfied.
- Once upstream merges the fix (issue #241 / PR #238) and cuts a release, open a follow-up to delete the patch block from `install-audio-driver.sh`.
