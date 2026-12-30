#!/usr/bin/env bash
# Build the Broadcom `wl` kmod against the image's kernel and install it.
# akmods' %post hook refuses to run as root, so build as an unprivileged
# user against the SRPM that akmod-wl drops in /usr/src/akmods.
set -euo pipefail

dnf5 install --assumeyes akmods kmodtool rpm-build gcc make

# Fedora prunes old kernel-devel builds; if the image's kernel is gone from
# the repos, fall back to the latest available kernel package set.
KERNEL_VER=$(rpm -q kernel --queryformat '%{VERSION}-%{RELEASE}.%{ARCH}\n' | tail -1)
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

# akmod-wl ships the kmod SRPM; its %post (akmods-ostree-post) expects an
# ostree %post sandbox, so skip scripts and build manually below.
dnf5 install --assumeyes --setopt=tsflags=noscripts akmod-wl

useradd -m akmodbuilder
mkdir -p /tmp/kmods && chown akmodbuilder:akmodbuilder /tmp/kmods
runuser -u akmodbuilder -- akmodsbuild --quiet --kernels "${KERNEL_VER}" \
  --outputdir /tmp/kmods /usr/src/akmods/wl-kmod.latest

kmod_rpm=$(find /tmp/kmods -name 'kmod-wl-*.rpm' -print -quit)
[ -n "${kmod_rpm}" ] || { echo "no kmod-wl rpm produced"; exit 1; }
dnf5 install --assumeyes "${kmod_rpm}"
depmod "${KERNEL_VER}"
modinfo -k "${KERNEL_VER}" wl | grep -q "vermagic:.*${KERNEL_VER}" \
  || { echo "wl kmod vermagic does not match kernel ${KERNEL_VER}"; exit 1; }

userdel -r akmodbuilder
rm -rf /var/cache/akmods /run/akmods
dnf5 clean all
