# kinoite-base Specification

## Purpose

Defines the Fedora Kinoite-based base image this repository builds instead of a Universal Blue base: Fedora-project base, negativo17 multimedia, Flathub, staged automatic updates, and out-of-tree kernel modules built at image build time.

## Requirements

### Requirement: Kinoite base comes from the Fedora project
The kinoite image SHALL be built `FROM quay.io/fedora/fedora-kinoite:44` and SHALL NOT
reference any `ghcr.io/ublue-os/*` or other Universal Blue artifact. The derived images
(`workstation`, `tablet`, `family-macbook`, `macbook`, `htpc`) SHALL NOT reference any
`ublue-os` artifact either. The `bootc` lint SHALL pass.

#### Scenario: No Universal Blue references remain
- **WHEN** the repository is searched for `ublue-os`, `ublue`, or `ujust` outside
  documentation and the `bazzite`-based steamdeck image
- **THEN** no matches are found in any Containerfile, script, or overlay

#### Scenario: Base identity check
- **WHEN** the built kinoite image is inspected
- **THEN** its base layers originate from `quay.io/fedora/fedora-kinoite:44`
  and `bootc container lint` exits successfully

### Requirement: Multimedia stack from negativo17
The kinoite image SHALL enable negativo17's `fedora-multimedia` repo with a higher
purity than Fedora (`priority=90`) and SHALL distro-sync and versionlock the mesa stack
(mesa-dri-drivers, mesa-filesystem, mesa-libEGL, mesa-libGL, mesa-libgbm,
mesa-vulkan-drivers, plus the intel media drivers, libva, libheif/libva-utils,
intel-gmmlib) from it, so 32-bit multilib and 64-bit mesa stay in sync for the
nvidia/Optimus and Wine/Steam use cases.

#### Scenario: mesa matches across multilib
- **WHEN** the htpc image is inspected
- **THEN** the x86_64 and i686 mesa packages come from `fedora-multimedia` at the
  same upstream version

### Requirement: Flatpak uses Flathub
The image SHALL remove Fedora's `fedora-flathub-remote` (if present) and SHALL ship a
`flathub.flatpakrepo` so Flathub is the default remote, matching prior behavior.

#### Scenario: Flathub is the configured remote
- **WHEN** the image boots and `flatpak remotes` runs
- **THEN** `flathub` is present and no `fedora` remote that shadows it remains

### Requirement: Staged automatic updates
The image SHALL enable `rpm-ostreed-automatic.timer` (staged, not auto-apply) and the
flatpak system/user update timers, matching the update behavior the ublue base
previously provided.

#### Scenario: Automatic update timer is active
- **WHEN** the image boots
- **THEN** `rpm-ostreed-automatic.timer` is enabled and rpm-ostreed is configured
  for staged automatic updates

### Requirement: Out-of-tree kernel modules build against the image kernel
`macbook` SHALL build the Broadcom `wl` module and `htpc` SHALL build the NVIDIA
`nvidia.ko` module at image build time, against the exact `kernel-core` NVR installed
in the image, using the module source from RPM Fusion (`akmod-wl`) and negativo17's
`fedora-nvidia-580` repo (`akmod-nvidia`) respectively. A failed module build SHALL
fail the image build. Secure Boot is out of scope: modules are unsigned.

#### Scenario: kmod matches the running kernel
- **WHEN** the macbook or htpc image boots and the module loads
- **THEN** `modinfo` reports a `vermagic` matching the running kernel exactly

#### Scenario: Build failure fails the build
- **WHEN** the kernel module fails to compile against the image's kernel
- **THEN** the image build exits nonzero and no image is published

### Requirement: htpc ships the NVIDIA 580 LTS driver
The htpc image SHALL install the NVIDIA 580 LTS userspace stack from negativo17's
`fedora-nvidia-580` repo (driver, xorg driver, CUDA libs, multilib i686 counterparts,
`nvidia-modprobe`, `nvidia-persistenced`, `nvidia-settings`), with the kmod version
matching the driver version, dracut configured to force-load `nvidia`, the negative17
selinux policy for nvidia containers installed, and the RPM Fusion and Cisco repos
disabled during the nvidia install and re-enabled afterwards. NVIDIA 5xx userspace
SHALL NOT be installed (Pascal support ended after 580).

#### Scenario: Driver version is 580 LTS and consistent
- **WHEN** the htpc image is inspected
- **THEN** `nvidia-smi` reports a 580.x driver and the `kmod-nvidia` and
  `nvidia-driver` packages report the same upstream version

#### Scenario: Wayland session has forced nvidia preload
- **WHEN** the htpc image's dracut configuration is inspected
- **THEN** `force_drivers` includes `nvidia` (with i915/amdgpu preloaded)

### Requirement: htpc retains mesa/nvidia repo hygiene
The negativo17 repositories SHALL be disabled or at Fedora's priority after the nvidia
install completes, except for `fedora-multimedia` which remains enabled at priority 90,
and RPM Fusion plus `fedora-cisco-openh264` SHALL be left enabled as the base image
provides them.

#### Scenario: Repos after install
- **WHEN** the htpc image is inspected
- **THEN** `fedora-multimedia` is enabled at priority 90, `fedora-nvidia-580` is
  disabled, and RPM Fusion free/nonfree are enabled

### Requirement: ublue-specific workarounds are retained where still applicable
The kinoite image SHALL retain the CJK fontconfig compatibility symlink for Fedora 44
and install `fedora-repos-archive`; it SHALL NOT install `ublue-os-*` packages,
`ujust`, or `coreos-sulogin-force-generator`.

#### Scenario: No ublue artifacts
- **WHEN** the kinoite image is inspected for `/usr/share/ublue-os` and `rpm -q` for
  `ublue-os-*`
- **THEN** neither exists
