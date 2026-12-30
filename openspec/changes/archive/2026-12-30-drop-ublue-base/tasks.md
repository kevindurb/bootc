## 1. Base image swap (kinoite)

- [x] 1.1 Change `containers/kinoite/Containerfile` to `FROM quay.io/fedora/fedora-kinoite:44`
- [x] 1.2 Add negativo17 `fedora-multimedia` repo (priority 90); `distro-sync` the mesa/media package set from it (mesa-dri-drivers, mesa-filesystem, mesa-libEGL, mesa-libGL, mesa-libgbm, mesa-va-drivers, mesa-vulkan-drivers, intel-gmmlib, intel-mediasdk, intel-vpl-gpu-rt, libva, libva-intel-media-driver); `versionlock` the set. Note: libheif dropped (negativo17's build needs a newer vvenc than the rpmfusion ffmpeg here); intel-media packages are x86_64-only and skipped elsewhere
- [x] 1.3 Remove `fedora-flathub-remote` if present; install Flathub's `flathub.flatpakrepo` to `/etc/flatpak/remotes.d/`
- [x] 1.4 Enable `rpm-ostreed-automatic.timer` and set staged automatic updates in rpm-ostreed config; enable flatpak system/user update timers (verify unit names on F44; document if absent)
- [x] 1.5 `versionlock` `qt6-*`; install `fedora-repos-archive`; add CJK fontconfig symlink for F44 (`/usr/share/fonts/noto-cjk`)
- [x] 1.6 Keep/verify: waydroid, plasma-discover-rpm-ostree install, `uninstall-firefox.sh`, PQ-kex overlay; `bootc container lint` passes
- [x] 1.7 Verify built image: no `ublue-os-*` packages, no ublue repos/files, `flathub` remote present, `rpm-ostreed-automatic.timer` enabled

## 2. macbook — Broadcom WiFi without ublue akmods

- [x] 2.1 Replace `COPY --from=ghcr.io/ublue-os/akmods:main-44` with a build step that compiles `wl` from RPM Fusion nonfree `akmod-wl` against the image's `kernel-core` NVR (install `kernel-devel`; fall back to latest available kernel set if exact NVR is gone, per family-macbook pattern)
- [x] 2.2 Install the built module into `/usr/lib/modules/<kver>/`, run depmod, and `bootc container lint`
- [ ] 2.3 Remove ublue akmods repo/digest references; confirm image builds in CI

## 3. htpc — NVIDIA 580 LTS without ublue

- [ ] 3.1 Add negativo17 `fedora-nvidia-580` repo (pinned 580.x); remove `FROM ...akmods-nvidia-lts` stage and `ublue-os/nvidia-install.sh` invocation
- [ ] 3.2 Delete the kernel-erase/reinstall block and the ublue kernel `versionlock`; identify the image kernel NVR and install matching `kernel-devel`
- [ ] 3.3 Install 580 userspace RPMs: nvidia-driver, nvidia-driver-cuda{,-libs}, nvidia-driver-libs, nvfbc/xorg-x11-nvidia, nvidia-modprobe, nvidia-persistenced, nvidia-settings, libnvidia-fbc, `nvidia-driver-selinux`, plus i686 multilib counterparts (driver-libs, cuda-libs, nvfbc, ml, gpucomp)
- [ ] 3.4 Build `kmod-nvidia` at build time via akmods against the image kernel; fail the build on error; verify `modinfo` vermagic matches the running kernel NVR
- [ ] 3.5 Keep dracut `force_drivers nvidia` with i915/amdgpu preloaded; keep `nvidia-persistenced` enablement; install the nvidia SELinux policy module
- [ ] 3.6 Keep the repo choreography: disable `rpmfusion*` + `fedora-cisco-openh264` during install, re-enable after; keep `fedora-multimedia` at priority 90; confirm mesa multilib versions match x86_64
- [ ] 3.7 Drop ublue-specific remnants (supergfxctl is a no-op for htpc, already skipped; remove now-dead comments/ENV referencing akmods)
- [ ] 3.8 Verify htpc boots in the boot test and `nvidia-smi` reports 580.x inside the QEMU guest if GPU passthrough is available, otherwise verify kmod presence/vermagic only

## 4. Documentation and hygiene

- [x] 4.1 Update README base-image table and any ublue mentions (`README.md`, `containers/*/README*`, comments)
- [x] 4.2 `grep -ri 'ublue' --exclude-dir=.git` returns nothing outside `steamdeck` (bazzite, intentionally kept) and archived openspec changes
- [x] 4.3 Confirm `boot-testing` workflow still covers the renamed/rebased images; confirm weekly build schedule unchanged
- [x] 4.4 Note in README that all kinoite-family images now rebase cleanly from pre-change deployments (same refs), and that `bootc rollback` remains the escape hatch
