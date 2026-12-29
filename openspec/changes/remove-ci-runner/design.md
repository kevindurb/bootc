## Context

`ci-runner` is a Fedora-bootc image carrying a Forgejo Actions runner (pinned, checksum-verified binary), Tailscale, rootless podman tooling, and cloud-init for first-boot registration. It is built weekly/on-push by `.github/workflows/build.yml`, published as `ghcr.io/kevindurb/ci-runner`, booted as a KubeVirt VM (cloud-init via a `ci-runner-cloudinit` secret), and repacked as a qcow2 containerDisk by `.github/workflows/build-runner-disk.yml` on `ci-runner-disk/*` release tags. It is no longer used. No other image in this repo builds `FROM` it; nothing else references it except README docs and the in-flight `force-ssh-pq-kex` change.

## Goals / Non-Goals

**Goals:**
- Remove everything in this repo that builds, publishes, signs, or documents `ci-runner` and `ci-runner-disk`.
- Delete the published `ghcr.io/kevindurb/ci-runner` and `ghcr.io/kevindurb/ci-runner-disk` packages and the `ci-runner-disk/*` GitHub releases.
- Leave the tree consistent: no dangling references, no broken workflows.

**Non-Goals:**
- No changes to any other image.
- No edits to the in-flight `force-ssh-pq-kex` change (its ci-runner references will be dropped when that change is next touched).
- Decommissioning the KubeVirt VM and the `ci-runner-cloudinit` secret in the cluster — lives outside this repo; called out as a follow-up for the operator.
- No changes to historical openspec changes (`drop-docker-digest-pins`, etc.), which reference ci-runner accurately as history.

## Decisions

- **Delete `build-runner-disk.yml` outright rather than disable it.** The workflow's only trigger sources are `ci-runner-disk/*` releases and manual dispatch with a ci-runner-disk default tag; with the image gone it can only fail or republish stale artifacts. Keeping a disabled workflow is clutter. Alternative considered: leave it for historical rebuilds — rejected, since the qcow2 release assets are being deleted too.
- **Delete the published packages and releases as tasks in this change**, using `gh` (`gh api --method DELETE /user/packages/container/ci-runner` and `.../ci-runner-disk`, plus `gh release delete` for each `ci-runner-disk/*` tag). Package deletion is irreversible; tasks must list what will be deleted and confirm each target before deleting. Alternative considered: leave artifacts published — rejected by the requester; unused signed images are supply-chain surface.
- **README surgical edit only**: drop `ci-runner` from the PQ-KEX paragraph. The image table does not list ci-runner; no other README section mentions it.
- **No spec delta.** No main specs exist under `openspec/specs/`, and no capability requirements change. The `ssh-post-quantum-kex` delta lives in the unarchived `force-ssh-pq-kex` change and is explicitly out of scope.
- **Post-merge verification**: after the merge commit lands, `git grep -i ci-runner` (excluding `openspec/`) must return nothing, and the next Build workflow run must not contain a `ci-runner` job.

## Risks / Trade-offs

- [Deleting the ghcr packages breaks any still-running reference to `ghcr.io/kevindurb/ci-runner`] → The VM is unused; operator confirms the VM/secret are decommissioned (tracked as a manual follow-up task) before deleting packages.
- [`force-ssh-pq-kex` task 2.1 tells the implementer to build/verify ci-runner] → Noted in proposal and tasks; that change's owner (the user) updates it separately. This change must not merge before that is acknowledged, or the apply of force-ssh-pq-kex will hit a missing directory.
- [Workflow matrix typo reintroduced / dangling reference] → Post-merge `git grep` check in tasks catches it.
- [Deleting releases removes the only copies of the qcow2] → Intended; the qcow2 is rebuildable from git history if ever needed, and the image is being retired.

## Migration Plan

1. Merge the removal PR (workflow + container dir + README).
2. Confirm the post-merge Build run is green without a `ci-runner` job.
3. Delete each `ci-runner-disk/*` release via `gh release delete <tag>`. Delete the git tag too if and only if it exists solely for the disk pipeline (verify with `git log`/tag inspection before deleting); otherwise leave the tag.
4. Delete the two ghcr packages via `gh api`.
5. Operator: decommission the KubeVirt VM and `ci-runner-cloudinit` secret in the cluster.

Rollback: revert the merge commit; the deleted packages/releases are not restorable (qcow2 would need a rebuild from the reverted tree).

## Open Questions

None.
