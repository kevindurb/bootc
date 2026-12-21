# Tasks

## 1. Containerfile: Tailscale apt repo and package

- [x] 1.1 Add the Tailscale apt source to `containers/proxmox-ve/Containerfile`: `ADD --checksum=sha256:3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39` of `https://pkgs.tailscale.com/stable/debian/sid.noarmor.gpg` to `/usr/share/keyrings/tailscale-archive-keyring.gpg`, chmod 0644, and a deb822 `/etc/apt/sources.list.d/tailscale.sources` (`URIs: https://pkgs.tailscale.com/stable/debian`, `Suites: sid`, `Components: main`, `Signed-By` the keyring). Verify: the build's `apt-get update` output lists the `pkgs.tailscale.com` repo with no signature errors.
- [x] 1.2 Install `tailscale` with `--no-install-recommends` before the apt-lists cleanup step, and verify `apt-cache policy tailscale` in the build output shows the `pkgs.tailscale.com` candidate.
- [x] 1.3 Enable `tailscaled.service` alongside the existing PVE `systemctl enable` line, and verify the unit is enabled (`systemctl is-enabled tailscaled` prints `enabled`) in the built image.

## 2. Documentation

- [x] 2.1 Update `containers/proxmox-ve/README.md` so the sub-README explicitly states the image ships Tailscale: (a) add a bullet to the top-of-file feature summary (alongside the Base/PVE packages/Kernel/Root filesystem/ZFS/Networking bullets) stating that Tailscale is installed from the official Tailscale apt repo with `tailscaled` enabled but not enrolled, and that enrollment is operator-run `tailscale up`; (b) add a build-notes bullet describing the Tailscale repo (official, sid suite, key sha256 + fingerprint `2596 A99E AAB3 3821 893C 0A79 458C A832 957F 5868`, rotation = update checksum deliberately); (c) provenance-table rows for the keyring; (d) a deploy note that the node joins a tailnet only via operator-run `tailscale up` (no key baked in; state persists in `/var/lib/tailscale`). Verify: the top feature list mentions Tailscale, and every new command/claim in the README matches the Containerfile.
- [x] 2.2 Document the Tailscale verification in the README's build-verification section. Done as a note covering the checks actually run (image builds; `bootc container lint` exits 0; `apt-get update` fetches `pkgs.tailscale.com`; `tailscale 1.106.6` installed; `apt-cache policy tailscale` candidate from `pkgs.tailscale.com`; `systemctl is-enabled tailscaled.service` → `enabled`). `is-active`/`tailscale status` on a booted node and tailnet enrollment are explicitly marked unverified in the README.

## 3. Build and boot verification

- [x] 3.1 Build the image (`sudo podman build -t localhost/proxmox-ve containers/proxmox-ve`) and confirm it succeeds, `tailscaled` is enabled, and `bootc container lint` still exits 0. Verify: clean build log + lint exit 0.
- [x] 3.2 ~~Boot-test per the existing README procedure~~ — **waived by the user** ("we really don't need to boot the vm to test it, if the image builds im certain its fine"). Not performed: QEMU boot, `tailscaled` active on a booted node, and tailnet enrollment via `tailscale up` (no auth key available). What was verified instead: clean build, lint exit 0, package installed from the official repo with pinned key, `tailscaled` enabled, README documents the checks as unverified. A real boot test + a real `tailscale up --auth-key=...` remains the way to close this out fully.

## Workflow follow-up

- Archive the `proxmox-ve-image` change (or this one) so the two deltas merge cleanly; archive order between `proxmox-ve-image` and `proxmox-ve-tailscale` does not matter, but both must be archived before expecting either requirement in the main spec.
