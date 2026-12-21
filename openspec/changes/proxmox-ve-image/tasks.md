# Tasks

## 1. Scaffolding

- [ ] 1.1 Create `containers/proxmox-ve/` with a `Containerfile` based on `ghcr.io/bootcrew/debian-bootc` (record the pulled digest in a comment), plus a `policy-rc.d` deny-all so no package starts services during build — verify: `ls containers/proxmox-ve/` shows the files and the base image pulls and inspects cleanly.
- [ ] 1.2 Add `containers/proxmox-ve/README.md` documenting purpose, build command (`podman build -t localhost/proxmox-ve .`), and the accepted-risk list from design.md — verify: README contains build steps and the risk list.

## 2. Proxmox VE repository setup

- [ ] 2.1 Install the Proxmox archive keyring into `/usr/share/keyrings/proxmox-archive-keyring.gpg` (official download, sha256 noted in README) and add `pve-no-subscription` as a deb822 `.sources` file — verify: `apt-get update` completes with no signature errors from the Proxmox repo.

## 3. Kernel swap (the load-bearing step)

- [ ] 3.1 Before any PVE package is installed, `dpkg-divert` `proxmox-kernel-helper` (and `proxmox-boot-tool` if present) to `/bin/true`; verify: `dpkg-divert --list | grep proxmox` shows both entries.
- [ ] 3.2 `apt-get install proxmox-kernel-7.0-*` (or current pinned meta from `proxmox-default-kernel`), then purge all Debian `linux-image-*` packages; verify: `ls /usr/lib/modules` shows exactly one kernel directory.
- [ ] 3.3 Copy `/boot/vmlinuz-<kver>-pve` to `/usr/lib/modules/<kver>/vmlinuz`; verify: file exists in the image tree.
- [ ] 3.4 Verify ZFS is present in the image: `ls /usr/lib/modules/<kver>/kernel/zfs/` is non-empty (else stop and investigate before proceeding).

## 4. initramfs for the bootc root

- [ ] 4.1 Install dracut, recreate the initramfs for the PVE kernel with the `bootc` module (adapted bootcrew `initramfs.sh`, targeting the PVE kver explicitly); verify: `lsinitrd /usr/lib/modules/<kver>/initramfs.img` lists the bootc/composefs/ostree modules.
- [ ] 4.2 Confirm the old Debian-kernel initramfs artifacts are gone; re-run `bootc container lint` inside or against the image and have it pass.

## 5. Networking swap

- [ ] 5.1 Remove netplan and systemd-networkd config; install `ifupdown2`; write `/etc/network/interfaces` with `lo` and a static-bridge `vmbr0` example; verify: `ifquery --list` parses, and the file parses with `ifreload --all --no-act` semantics (or documented equivalent dry-run).

## 6. Proxmox userland

- [ ] 6.1 Install `proxmox-ve`, `zfsutils-linux`, `chrony` (keep `policy-rc.d` in place); verify: `apt-cache policy proxmox-ve` shows it installed, `dpkg -l | grep proxmox` lists pve-manager, and no Proxmox postinst aborts the transaction (build log clean).
- [ ] 6.2 Confirm PVE units are enabled for first boot (pveproxy, pvedaemon, pveproxy.service, pve-cluster) via systemctl enablement in the image; verify: enablement symlinks exist under `/etc/systemd/system` or `/etc/systemd/system/*.wants`.

## 7. Boot validation

- [ ] 7.1 Build `localhost/proxmox-ve`, then build a disk image with `bootc install to-disk` (or documented equivalent) into a raw file; verify: image builds and `bootc container lint` exits 0.
- [ ] 7.2 Boot the raw image in qemu/kvm; verify: system reaches multi-user, `pveversion` reports Proxmox VE 9.x on the pve kernel, `https://localhost:8006` responds (no certificate validity requirement), `modprobe zfs` succeeds, `ip link show vmbr0` shows the bridge; capture results in the README.
- [ ] 7.3 Record the verified base-image digest and working build/boot commands in `containers/proxmox-ve/README.md`; verify: README reflects exactly what was run (not the aspirational version).
