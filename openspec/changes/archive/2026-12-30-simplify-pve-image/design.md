## Context

`containers/proxmox-ve/Containerfile` grew via many task-scoped edits. It now carries narration comments (task numbers, restated commands), a chrony + AppArmor-override pair inherited from convention, and two overlapping "recreate the dpkg FHS directories" blocks. The cloud-init change is merged, so the file is stable enough to slim.

## Goals / Non-Goals

**Goals:** shorter Containerfile and README; one NTP client (the base's systemd-timesyncd); no behavior change beyond that swap; build and boot test still green.

**Non-Goals:** base image changes; kernel-purge/initramfs rework; Tailscale; spec rewrite (including the stale `vmbr0` requirement); any change to the seed/cloud-init flow.

## Decisions

- **chrony → systemd-timesyncd.** PVE does not require chrony; the base enables networkd/resolved/ssh and Debian's preset enables timesyncd. Removing the chrony install, the `/etc/apparmor.d/local/usr.sbin.chronyd` override, and the `systemctl mask systemd-timesyncd` line leaves the base default in place. The implementation must verify timesyncd is actually enabled in the built image (`systemctl is-enabled systemd-timesyncd`) rather than assume the preset survived the build; if it is disabled, enable it explicitly in the Containerfile.
- **Comment policy: keep only why-comments.** Keep diversion rationale, the vmlinuz/initramfs steps, the apt-dir pre-creation reason, the seed-required networking note, and the cloud-init drop-in rationale. Delete task numbers, step banners, and comments that restate the adjacent command.
- **Single FHS-repair block.** The first `apt-get update` strictly needs `/var/lib/apt/lists/partial`, `/var/cache/apt/archives/partial`, `/var/log/apt`, `/var/tmp@1777`, `/var/log/dpkg.log`. Move everything else (including the `/var/roothome` mode-0700 dir and the `/var/lib/{sgml-base,man-db,...}` mkdir set) into the trailing FHS-repair block so there is one authoritative place. No behavior change — the same directories still exist before the first apt call that needs them.
- **No new packages, no removed packages other than chrony.** Anything beyond this is scope creep; kernel machinery stays because the base ships a Debian kernel the PVE kernel must replace.
- **No spec deltas.** Requirements in `proxmox-ve-image` are untouched; NTP client choice is below the spec's granularity.

## Risks / Trade-offs

- [timesyncd not enabled after chrony removal] → Verify with `systemctl is-enabled systemd-timesyncd` inside the built image / boot test; enable it in the Containerfile if disabled.
- [Prose trim deletes a non-obvious constraint someone relied on] → Keep why-comments enumerated in the comment policy; diff review is against the post-cloud-init file, which is fresh.
- [FHS-block merge breaks the first apt transaction] → The pre-first-apt block keeps the minimal set; `bootc container lint` + boot test gate the merge.

## Migration Plan

Not applicable — no deployed state to migrate. NTP clients coexist harmlessly for one boot cycle; rolling forward just works, rolling back restores chrony.
