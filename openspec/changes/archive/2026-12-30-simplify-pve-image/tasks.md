## 1. Containerfile

- [x] 1.1 Remove the chrony package from the `proxmox-ve` install line, the `/etc/apparmor.d/local/usr.sbin.chronyd` override block, and `systemctl mask systemd-timesyncd.service`; leave the base's NTP client to systemd-timesyncd (verify enabled post-build; enable it explicitly in the Containerfile if the preset does not)
- [x] 1.2 Strip narration comments (task numbers, restated commands); keep only non-obvious why-comments: diversion rationale, vmlinuz/initramfs steps, pre-apt directory creation, cloud-init drop-in rationale
- [x] 1.3 Collapse the duplicated apt/FHS directory prep into one authoritative FHS-repair block at the end; keep only the minimal set the first `apt-get update` needs inline
- [x] 1.4 Sanity-check the result: `grep -i chrony containers/proxmox-ve/Containerfile` returns nothing

## 2. README

- [x] 2.1 Delete the "Historical: verification of the pre-rebase image" section
- [x] 2.2 Remove chrony mentions (AppArmor bullet, timesyncd-mask bullet, stale verification reference)
- [x] 2.3 Condense duplicated cloud-init/seed prose without dropping the seed contract or the accepted-risks list

## 3. Verify

- [x] 3.1 Build the image (`sudo podman build -t localhost/proxmox-ve containers/proxmox-ve`) and run `bootc container lint` — expect exit 0 and no new warnings
- [ ] 3.2 Boot-test the built image (QEMU per `containers/proxmox-ve/README.md` or the repo's `tests/boottest` flow); confirm: multi-user target reached, `pveproxy`/`pvedaemon`/`pve-cluster` active, no chrony unit, `systemctl is-enabled systemd-timesyncd` reports enabled/static, `cloud-init status` healthy (seed path unchanged)
