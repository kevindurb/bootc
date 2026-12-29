## Why

The `ci-runner` image (a Forgejo Actions runner on fedora-bootc, run as a KubeVirt VM) is no longer used. It exists only to build/run CI workloads that have moved elsewhere, and keeping it means maintaining a Fedora-bootc image, a qcow2 repack pipeline, and published registry artifacts for no benefit. Remove it.

## What Changes

- **BREAKING**: Remove the `ci-runner` image definition (`containers/ci-runner/`).
- **BREAKING**: Remove the `ci-runner` job from `.github/workflows/build.yml`.
- **BREAKING**: Remove `.github/workflows/build-runner-disk.yml`, which exists solely to repack the ci-runner qcow2 as a KubeVirt containerDisk (`ghcr.io/kevindurb/ci-runner-disk`).
- Update `README.md`: drop `ci-runner` from the SSH post-quantum key exchange section (image list).
- Delete the published artifacts: the `ghcr.io/kevindurb/ci-runner` and `ghcr.io/kevindurb/ci-runner-disk` packages and the `ci-runner-disk/*` GitHub releases that carried the qcow2.
- Note (do not edit): the in-flight `force-ssh-pq-kex` change references `ci-runner` (spec delta, proposal, design, and unchecked task 2.1). That change's artifacts must drop those references when it is next touched; this change does not modify them.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

None. No main specs exist under `openspec/specs/` and this change removes an image rather than changing spec-level behavior. The only spec mentioning ci-runner is the unarchived `ssh-post-quantum-kex` delta inside the in-flight `force-ssh-pq-kex` change, which is out of scope here.

## Impact

- `containers/ci-runner/` — deleted (Containerfile, overlay: tailscale-up.sh, forgejo-runner/podman-gc/tailscale-up systemd units, pq-kex ssh drop-ins).
- `.github/workflows/build.yml` — `ci-runner` job removed.
- `.github/workflows/build-runner-disk.yml` — deleted.
- `README.md` — ci-runner removed from the PQ-KEX image list.
- External: `ghcr.io/kevindurb/ci-runner` and `ghcr.io/kevindurb/ci-runner-disk` packages deleted; `ci-runner-disk/*` GitHub releases deleted. The Kubernetes cluster that ran the ci-runner VM (KubeVirt, cloudInitNoCloud secret `ci-runner-cloudinit`) is outside this repo and out of scope, but the VM/secret should be decommissioned separately.
- No other images depend on `containers/ci-runner` (nothing builds `FROM` it).
