#!/usr/bin/env bash
# Build and install the NVIDIA 580 LTS driver (Pascal-class GPUs) from
# negativo17's fedora-nvidia-580 repo. The kmod is compiled against the
# kernel installed in the image; fail the build if it cannot be built.
set -euo pipefail

if [ "$(uname -m)" != "x86_64" ]; then
  echo "htpc is x86_64-only: the NVIDIA 580 driver has no arm64 build" >&2
  exit 1
fi

dnf5 install --assumeyes akmods kmodtool rpm-build gcc make

dnf5 config-manager addrepo --from-repofile=https://negativo17.org/repos/fedora-nvidia-580.repo
# fedora-multimedia (priority 90, from the base image) carries the current
# nvidia driver; make sure the 580 LTS branch wins for nvidia packages.
dnf5 config-manager setopt fedora-nvidia-580.priority=80 \
&& dnf5 config-manager setopt 'rpmfusion*'.enabled=0 fedora-cisco-openh264.enabled=0

KERNEL_VER=$(rpm -q kernel-core --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}\n')
# Fedora prunes old kernel-devel builds; if the image's kernel is gone from the
# repos, move the whole kernel set to the newest available kernel-devel.
if ! dnf5 install --assumeyes "kernel-devel-${KERNEL_VER}"; then
  KERNEL_VER=$(dnf5 repoquery --available --latest-limit 1 --qf '%{version}-%{release}.%{arch}' kernel-devel)
  dnf5 install --assumeyes --allowerasing \
    "kernel-${KERNEL_VER}" \
    "kernel-core-${KERNEL_VER}" \
    "kernel-modules-${KERNEL_VER}" \
    "kernel-modules-core-${KERNEL_VER}" \
    "kernel-modules-extra-${KERNEL_VER}" \
    "kernel-devel-${KERNEL_VER}"
fi

# Install akmod-nvidia FIRST with scriptlets disabled: nvidia-driver pulls in
# nvidia-kmod-common which Requires the nvidia-kmod virtual (provided by
# akmod-nvidia); without this pre-install, the userspace transaction would
# drag akmod-nvidia in and run its ostree-sandbox %post as root, which fails.
# Its %post is also unnecessary — we build the kmod manually below.
dnf5 install --assumeyes --setopt=tsflags=noscripts akmod-nvidia

# Userspace (x86_64) — 580 LTS, last branch with Pascal support
dnf5 install --assumeyes \
  libnvidia-cfg \
  libnvidia-gpucomp \
  libnvidia-ml \
  libnvidia-fbc \
  nvidia-kmod-common \
  nvidia-driver \
  nvidia-driver-cuda \
  nvidia-driver-cuda-libs \
  nvidia-driver-libs \
  nvidia-libXNVCtrl \
  nvidia-modprobe \
  nvidia-persistenced \
  nvidia-settings \
  nvidia-xconfig \
  xorg-x11-nvidia \
  egl-wayland \
  libva-nvidia-driver

# Multilib (32-bit) for Steam/Proton
dnf5 install --assumeyes \
  libnvidia-fbc.i686 \
  libnvidia-gpucomp.i686 \
  libnvidia-ml.i686 \
  nvidia-driver-cuda-libs.i686 \
  nvidia-driver-libs.i686

# SELinux policy for the nvidia container interface (ships in fedora-multimedia)
dnf5 install --assumeyes nvidia-driver-selinux || true

# Build kmod-nvidia as an unprivileged user (akmodsbuild refuses root)
useradd -m akmodbuilder
mkdir -p /tmp/kmod-nvidia && chown akmodbuilder:akmodbuilder /tmp/kmod-nvidia
runuser -u akmodbuilder -- akmodsbuild --quiet --kernels "${KERNEL_VER}" \
  --outputdir /tmp/kmod-nvidia /usr/src/akmods/nvidia-kmod.latest

kmod_rpms=$(find /tmp/kmod-nvidia -name 'kmod-nvidia-*.rpm')
[ -n "${kmod_rpms}" ] || { echo "no kmod-nvidia rpm produced"; exit 1; }
dnf5 install --assumeyes ${kmod_rpms}

modinfo -k "${KERNEL_VER}" nvidia | grep -q "vermagic:.*${KERNEL_VER}" \
  || { echo "nvidia kmod vermagic does not match kernel ${KERNEL_VER}"; exit 1; }
depmod "${KERNEL_VER}"

userdel -r akmodbuilder

dnf5 clean all
