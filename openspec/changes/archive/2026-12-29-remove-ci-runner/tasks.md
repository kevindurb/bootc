## 1. Remove image definition and build wiring

- [x] 1.1 Delete `containers/ci-runner/` (Containerfile and overlay: tailscale-up.sh, forgejo-runner.service, podman-gc.service/.timer, tailscale-up.service, pq-kex ssh drop-ins).
- [x] 1.2 Remove the `ci-runner` job from `.github/workflows/build.yml`.
- [x] 1.3 Delete `.github/workflows/build-runner-disk.yml`.
- [x] 1.4 Edit `README.md`: drop `ci-runner` from the SSH post-quantum key exchange section (keep the remaining image list intact).

## 2. Verify the tree is clean

- [x] 2.1 Run `git grep -i 'ci-runner\|ci_runner' -- . ':!openspec'` and confirm zero matches (openspec history and the out-of-scope `force-ssh-pq-kex` change are excluded).
- [x] 2.2 Confirm `.github/workflows/build.yml` is valid (e.g. `actionlint` if available, or a YAML parse) and contains no `ci-runner` reference.
- [x] 2.3 Commit on a branch and open a PR; after merge, confirm the post-merge Build workflow run is green and has no `ci-runner` job. (PR #75 merged 2026-12-29 as fcb4e98. Post-merge run 52536555446 passed after one re-run of the failed m1-macbook job (transient quay.io CDN EOF, unrelated to this change). Run contains no ci-runner job; all 12 jobs green.)

## 3. Delete published artifacts

- [x] 3.1 Verify with the operator that the ci-runner KubeVirt VM and the `ci-runner-cloudinit` secret are decommissioned or scheduled for decommission; do not delete packages before this is confirmed. (Confirmed by operator 2026-12-29.)
- [x] 3.2 Delete the four `ci-runner-disk/*` releases (`2026.11.28`, `2026.11.27.3`, `2026.11.27.2`, `2026.11.27`) with `gh release delete <tag> --repo kevindurb/bootc`; list them first with `gh release list` and confirm each target before deleting. (Done 2026-12-29; `gh release list` confirms no ci-runner-disk releases remain.)
- [x] 3.3 Delete the `ci-runner-disk/2026.11.28` git tag only if it exists solely for the disk pipeline (check with `git log`/tag inspection); leave it otherwise and note why. (All four disk tags were ancestors of main and existed solely for the disk pipeline; all four deleted from origin and locally 2026-12-29.)
- [x] 3.4 Delete the `ghcr.io/kevindurb/ci-runner` and `ghcr.io/kevindurb/ci-runner-disk` packages via `gh api --method DELETE /user/packages/container/ci-runner` and `gh api --method DELETE /user/packages/container/ci-runner-disk` (use the org path instead of `/user/` if the packages are org-owned); confirm both are gone with `gh api /user/packages/container` afterwards. (gh token lacked packages scope; operator deleted both packages via the GitHub web UI 2026-12-29.)

## 4. Follow-ups (not this repo)

- [x] 4.1 Note to the `force-ssh-pq-kex` change: task 2.1 and the spec delta/proposal/design reference `ci-runner`; drop those references when that change is next touched. Do not edit that change here. (Noted in PR #75 and the proposal Impact section.)
