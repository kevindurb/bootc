# Tasks

> Ordering note: the homelab `stage-2-staging-cluster` change (tasks 1.4/2.1/2.2) builds its install ISO from this image; it must not be applied before this change lands or staging gets installed without seed support.

## 1. Containerfile: install and configure cloud-init

- [x] 1.1 Add `cloud-init` to the `apt-get install` in `containers/proxmox-ve/Containerfile` (with `--no-install-recommends`), after the PVE install so the dependency resolution stays stable. Verify: build log shows cloud-init installed from trixie.
- [x] 1.2 Add `/etc/cloud/cloud.cfg.d/99-nocloud.cfg` (via a `printf` in the Containerfile) with `datasource_list: [NoCloud, None]`, `no_ssh_fingerprints: true` (no `debian` user exists in this image), `manage_etc_hosts: localhost`, and a `cloud_init_modules` list with `growpart`/`resizefs` removed (composefs cannot be resized in place). No `network:` key (it would be parsed as a network config, failing validation and shadowing the seed's network-config; the ENI renderer is used by default). Verify: file exists in the built image with exactly that content.
- [x] 1.3 Enable `cloud-init.target` alongside the existing `systemctl enable` line for the PVE services. Verify: the image carries the wanted symlink for cloud-init.target (via the same symlink check as before — a plain container run cannot start systemd).
- [x] 1.4 Remove the static `vmbr0` stanza from the shipped `/etc/network/interfaces` (keep `lo` and the `source /etc/network/interfaces.d/*` line); update the surrounding comment block to say networking is seed-provided.
- [x] 1.5 Trim the baked `/etc/hosts` to loopback entries only (drop the `pve` → `192.168.100.2` mapping).

## 2. Documentation

- [x] 2.1 Update `containers/proxmox-ve/README.md`: add a feature-summary bullet (cloud-init, NoCloud-only, seeded at first boot, ENI renderer), a seed section documenting the full contract with a working example — hostname, user + SSH key, `network-config` defining `vmbr0` on the real NIC, and an `/etc/hosts` entry via `write_files` with `append: true` (PVE requires the node hostname to resolve) — plus: a note that a seed is required (seedless boots are unsupported) and the boot test runs with a static-NIC overlay and cloud-init networking disabled, and an upgrade note for existing deployments (back up `/etc/network/interfaces`; re-create the bridge in `interfaces.d/` before rebooting into the new image). Include a one-line statement that `manage_etc_hosts: localhost` is deliberate (cloud-init manages only loopback lines; seed owns the node line) and a note that dropping the static vmbr0 means no baked-in LAN layout anywhere in the image.
- [x] 2.2 In the same README, keep the boot-test section accurate: note that the automated boot test injects SSH keys via `bootc install --root-ssh-authorized-keys` and does not attach a seed, so the seed path is verified manually per §3.

## 3. Build and boot verification

- [x] 3.1 Build the image (`podman build --platform linux/arm64 -t … containers/proxmox-ve`); confirm it succeeds and `bootc container lint` exits 0.
- [x] 3.2 Boot the CI-equivalent throwaway variant (overlay pointing at the QEMU NIC + `90-boottest-no-network.cfg` disabling cloud-init networking) with **no** seed attached; verify it reaches multi-user, SSH works, `pveproxy`/`pvedaemon`/`pve-cluster`/`pvestatd` are active, `cloud-init status` reports `done` with no failed stages, no units failed, `/etc/network/interfaces.d/` is empty, and `/etc/hosts` carries the loopback lines plus cloud-init's `127.0.1.1 pve` entry. Note: a bare image with no seed and no overlay does not complete networking (dhclient is AppArmor-confined); that configuration is unsupported.
- [x] 3.3 Boot a second throwaway variant with a CIDATA seed attached (`-drive file=seed.iso,media=cdrom`; seed sets a fixed hostname, one test user with an SSH key, an `/etc/hosts` line via `write_files`, and `network-config` `config: disabled`); verified: hostname is the seeded one, SSH with the seeded key works, `getent ahostsv4 $(hostname)` returns the seeded address, `/etc/network/interfaces.d/` is empty, `pve-cluster`/`pveproxy`/`pvedaemon`/`pvestatd` all active, `cloud-init status` reports `done` with no errors.
- [x] 3.4 Boot a third throwaway variant with a seed carrying `network-config` (static bridge `vmbr0` on the QEMU NIC, `gateway4` — `routes:` renders an unusable `post-up route add` because the image ships no `route(8)`) plus the `/etc/hosts` line; verified: `/etc/network/interfaces.d/50-cloud-init` exists, contains the ENI stanza, `vmbr0` comes up with the seeded address and default route, SSH works through it, and `getent ahostsv4 $(hostname)` returns the seeded address. Member NIC must be declared under `ethernets:` or the renderer crashes (`KeyError: None`).
- [x] 3.5 cloud-init logged growpart/resizefs errors on the composefs root; both modules were dropped from `cloud_init_modules` in the drop-in and §3.2–3.4 were re-verified clean.
- [x] 3.6 README verification section updated with the actual results; image rebuilt and linted after the 3.5 change (3.2–3.4 verified against the final build).

Notes from verification (not task items):
- Seed authoring: bridge member NICs must be declared under `ethernets:` or the ENI renderer crashes; use `gateway4`, not `routes:` (no net-tools in the image); `forward-delay: 0` is silently dropped by the renderer; the rendered file is `interfaces.d/50-cloud-init` with no extension and re-adds an `lo` stanza (harmless ifupdown2 duplicate warning).
- The arm64 boot test exercises the same config path; the x86_64 leg is exercised by CI.

## Out-of-band note

`just build-image` always passes the shared `/config.toml` (the `autumn` user blueprint). For the proxmox-ve ISO, drop the blueprint (or parameterize `just build-image`) so no user is baked into the ISO — identity belongs to the seed. Not done in this change; tracked here so it is not forgotten when staging/prod ISOs are built.
