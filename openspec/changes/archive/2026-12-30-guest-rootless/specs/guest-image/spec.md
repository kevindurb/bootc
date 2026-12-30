## ADDED Requirements

### Requirement: Rootless-capable package set
The image SHALL additionally contain `shadow-utils`, `passt`, `fuse-overlayfs`, `netavark`, and `aardvark-dns` on top of the base guest package set, so that podman can run fully unprivileged (user namespace setup, unprivileged networking, container-name DNS, overlay-on-userns fallback).

#### Scenario: Unprivileged container run works
- **WHEN** the image is booted and `core` runs `podman run --rm docker.io/library/hello-world`
- **THEN** the container runs and exits 0 without root privileges

#### Scenario: Rootless DNS resolution
- **WHEN** two containers join a user-created podman network as `core`
- **THEN** they resolve each other by container name via aardvark-dns

### Requirement: Dedicated unprivileged `core` user
The image SHALL contain a `core` user with uid 1000 and gid 1000, a locked password, a home directory, and subordinate uid/gid ranges (at least 65536 entries each) in `/etc/subuid` and `/etc/subgid`. The build SHALL fail if uid or gid 1000 is already claimed in the base image.

#### Scenario: Build fails on uid collision
- **WHEN** the base image ships an account at uid or gid 1000
- **THEN** the image build fails before publishing, with a clear message naming the conflicting account

#### Scenario: uid 1000 matches the data ownership model
- **WHEN** `core` runs a container mounting host files owned by uid 1000
- **THEN** the container's root can read and write those files with no idmapped mounts

### Requirement: `core` lingers, so user units start at boot
The image SHALL enable systemd linger for `core` (a `/var/lib/systemd/linger/core` marker created at build time), so the `core` user manager starts at boot without an interactive login.

#### Scenario: Boot without login starts user services
- **WHEN** the guest boots and no session is ever opened for `core`
- **THEN** `/run/user/1000/` exists and `systemctl --user` as `core` (via `machinectl` or equivalent) shows active user services

### Requirement: No per-guest identity baked in
The rootless additions SHALL NOT introduce per-guest state: no SSH keys, no tailscale enrollment, no machine-specific config, and no password for `core`. Identity remains the cloud-init seed's responsibility at first boot.

#### Scenario: Image inspection shows no identity material
- **WHEN** the image is inspected
- **THEN** `/home/core` contains no dotfiles with machine identity, no `authorized_keys`, and `core` has a locked password (`!` in `/etc/shadow`)
