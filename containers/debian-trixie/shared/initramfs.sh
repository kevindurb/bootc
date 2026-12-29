#!/usr/bin/env bash
# Vendored from bootcrew/mono @ 52c66e41a3abe2862c0fec4dc374f7d58f39fba4 (shared/initramfs.sh)
# Deliberate deviation: dracut defaults to the *host* kernel (fails inside
# containers whose host kernel is not installed in the image), so resolve the
# single module tree explicitly and pass --kver, mirroring the PVE image.
set -xeuo pipefail

kver="$(basename "$(find /usr/lib/modules -mindepth 1 -maxdepth 1 -type d | head -n1)")"

mkdir -p /usr/lib/dracut/dracut.conf.d/
printf "systemdsystemconfdir=/etc/systemd/system\nsystemdsystemunitdir=/usr/lib/systemd/system\n" | tee /usr/lib/dracut/dracut.conf.d/30-bootcrew-fix-bootc-module.conf
printf 'reproducible=yes\nhostonly=no\ncompress=zstd\nadd_dracutmodules+=" bootc "' | tee "/usr/lib/dracut/dracut.conf.d/30-bootcrew-bootc-container-build.conf"
dracut --force --kver "${kver}" "/usr/lib/modules/${kver}/initramfs.img"
