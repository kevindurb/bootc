# Tasks

## 1. Containerfile: install and configure cloud-init

- [ ] 1.1 Add `cloud-init` to the `apt-get install` in `containers/proxmox-ve/Containerfile` (with `--no-install-recommends`), after the PVE install so the dependency resolution stays stable. Verify: build log shows cloud-init installed from trixie.
- [ ] 1.2 Add `/etc/cloud/cloud.cfg.d/99-nocloud.cfg` (via a `printf` in the Containerfile) with `datasource_list: [NoCloud, None]` and `network: {renderers: [eni]}`. Verify: file exists in the built image with exactly that content.
- [ ] 1.3 Enable `cloud-init.target` alongside the existing `systemctl enable` line for the PVE services. Verify: `systemctl is-enabled cloud-init.target` prints `enabled` in the built image (or via `podman run --rm localhost/proxmox-ve systemctl is-enabled cloud-init.target` — account for the inability to boot systemd in a plain container run by checking the symlink under `/etc/systemd/system/multi-user.target.wants/` instead).

## 2. Documentation

- [ ] 2.1 Update `containers/proxmox-ve/README.md`: add a feature-summary bullet (cloud-init, NoCloud-only, seeded at first boot, ENI renderer), a deploy-time section showing how to build/attach a NoCloud seed (e.g. `cloud-localds`) and what it can set (hostname, user + SSH key, network-config), a note that the seeded network config coexists with the shipped static `vmbr0` default and that the seed is the place to override the bridge, and an accepted-risk/note entry that the image has no baked identity and cloud-init is inert without a seed.
- [ ] 2.2 In the same README, keep the boot-test section accurate: note that the automated boot test injects SSH keys via `bootc install --root-ssh-authorized-keys` and does not attach a seed, so the seed path is verified manually per §3.

## 3. Build and boot verification

- [ ] 3.1 Build the image (`sudo podman build -t localhost/proxmox-ve containers/proxmox-ve`); confirm it succeeds and `bootc container lint` exits 0.
- [ ] 3.2 Boot the throwaway QEMU variant (interfaces/hosts overlay pointing at the QEMU NIC, per the README) with **no** seed attached; verify it reaches multi-user, hostname is the image default, `cloud-init status` reports `done`/`disabled` with no failed stages, `journalctl -u cloud-init` shows no datasource errors, and the common boot bar checks pass.
- [ ] 3.3 Boot a second throwaway variant with a CIDATA seed attached (`-drive file=seed.iso,media=cdrom`; seed sets a fixed hostname, one test user with an SSH key, no network-config); verify hostname and that SSH with the seeded key succeeds; verify `/etc/network/interfaces.d/` is untouched and networking is as the overlay defines it.
- [ ] 3.4 Boot a third throwaway variant with a seed carrying `network-config` (DHCP on the guest NIC); verify `/etc/network/interfaces.d/50-cloud-init.cfg` exists, contains the ENI stanza, and the interface came up (or record why not and adjust the drop-in/overlay accordingly).
- [ ] 3.5 If cloud-init logs growpart/resizefs errors on the composefs root, add `growpart: {mode: off}` (or the module-disabling equivalent) to the drop-in and re-verify §3.2–3.4; otherwise leave it out.
- [ ] 3.6 Update the README verification section with the actual results (or explicitly mark §3.2–3.4 as not run and why), then rebuild/lint if 3.5 changed anything.
