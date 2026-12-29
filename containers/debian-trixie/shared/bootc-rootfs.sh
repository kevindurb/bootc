#!/usr/bin/env bash
# Vendored from bootcrew/mono @ 52c66e41a3abe2862c0fec4dc374f7d58f39fba4 (shared/bootc-rootfs.sh)
# Deliberate deviation from upstream: /var is wiped EXCEPT /var/lib/dpkg, which is
# preserved so dpkg/apt work inside the image (and in derived images) without any
# external dpkg-database reconstruction.
set -xeuo pipefail

DPKG_BACKUP=""
if [ -d /var/lib/dpkg ]; then
  DPKG_BACKUP=/dpkg-backup
  mv /var/lib/dpkg "${DPKG_BACKUP}"
fi

rm -rf /boot /home /root /usr/local /srv /opt /mnt /var /usr/lib/sysimage/log /usr/lib/sysimage/cache/pacman/pkg

if [ -n "${DPKG_BACKUP}" ]; then
  mkdir -p /var/lib
  mv "${DPKG_BACKUP}" /var/lib/dpkg
fi
mkdir -p /var/lib/apt/lists/partial /var/cache/apt/archives/partial /var/log/apt

mkdir -p /sysroot /boot /usr/lib/ostree /var

ln -sT sysroot/ostree /ostree && ln -sT var/roothome /root && ln -sT var/srv /srv && ln -sT var/opt /opt && ln -sT var/mnt /mnt && ln -sT var/home /home && ln -sT ../var/usrlocal /usr/local

echo "$(for dir in opt home srv mnt usrlocal ; do echo "d /var/$dir 0755 root root -" ; done)" | tee -a "/usr/lib/tmpfiles.d/bootc-base-dirs.conf"

printf "d /var/roothome 0700 root root -\nd /run/media 0755 root root -" | tee -a "/usr/lib/tmpfiles.d/bootc-base-dirs.conf"

# An empty /usr/lib/composefs/setup-root-conf.toml marks this image as
# composefs-native, which makes bootc default to the composefs backend
# (ostree backend is the fallback and only supports grub). Deliberately do
# NOT ship /usr/lib/ostree/prepare-root.conf, which would force the ostree
# backend. Empty file = all defaults (persistent /etc and /var).
mkdir -p /usr/lib/composefs
printf '# bootc composefs-native image (empty = defaults)\n' > /usr/lib/composefs/setup-root-conf.toml
