#!/bin/bash
set -euo pipefail

dnf5 install --assumeyes \
  gcc \
  make \
  patch \
  git \
  curl

# Fedora prunes old kernel-devel builds from the repos faster than the base
# image's pinned kernel gets archived, so pin to the base kernel and fall
# back to moving the whole kernel package set to the latest available
# kernel-devel version (an `install` on already-installed kernel packages
# is a no-op, so they must be pinned to the same NVR to stay in sync).
KERNEL_VER=$(rpm -q kernel --qf '%{VERSION}-%{RELEASE}.%{ARCH}\n' | tail -1)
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

git clone https://github.com/davidjo/snd_hda_macbookpro /tmp/mac-audio

# Kernel 7.3.6 carries the "ALSA: hda: Use linked list for jack table"
# change, which upstream master does not compile against yet. Carry the
# fix from upstream PR #238 (commit cdb49479) until it lands upstream.
# Hash-pinned; applies via git apply, and becomes a no-op via the reverse
# check once upstream merges it — delete this block then.
# https://github.com/davidjo/snd_hda_macbookpro/pull/238
curl -fSL --retry 3 -o /tmp/jacktbl-7.3.patch \
  https://github.com/davidjo/snd_hda_macbookpro/commit/cdb49479dd5449bd87b5d0f80524121642b7be9c.patch
echo '3f63ca74a42d7bec219bac347145e819f2dfb9d5a52ddd9b394cda5eabf979e0  /tmp/jacktbl-7.3.patch' | sha256sum -c -
if git -C /tmp/mac-audio apply --check /tmp/jacktbl-7.3.patch 2>/dev/null; then
  git -C /tmp/mac-audio apply /tmp/jacktbl-7.3.patch
elif git -C /tmp/mac-audio apply --reverse --check /tmp/jacktbl-7.3.patch 2>/dev/null; then
  echo "snd_hda_macbookpro already contains the jacktbl fix; skipping patch"
else
  echo "ERROR: jacktbl patch applies neither forward nor in reverse; upstream drift?" >&2
  exit 1
fi

# The upstream Makefile's install target calls unversioned `depmod -a`, which
# fails in a container build where the runner kernel differs from the target.
sed -i "s/depmod -a$/depmod -a ${KERNEL_VER}/" /tmp/mac-audio/Makefile

cd /tmp/mac-audio
bash install.cirrus.driver.sh -k "${KERNEL_VER}"

dnf5 clean all
rm -rf /tmp/mac-audio
