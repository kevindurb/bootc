#! /usr/bin/env bash
set -euo pipefail

dnf5 install --assumeyes \
    "https://download1.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm" \
    "https://download1.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm"

dnf5 config-manager addrepo --overwrite \
  --from-repofile=https://pkgs.tailscale.com/stable/fedora/tailscale.repo

# Ghostty is not packaged in Fedora yet; Terra carries it. Bazzite ships
# terra-release but disables the repo, so bootstrap it under its own id and
# make sure the real repo is enabled.
dnf5 install --assumeyes --nogpgcheck \
  --repofrompath="terra-bootstrap,https://repos.fyralabs.com/terra$(rpm -E %fedora)" \
  terra-release
dnf5 config-manager enable terra

dnf5 install --assumeyes dnf5-plugins

# Some base images (e.g. the Asahi Kinoite image) ship Fedora's ffmpeg-free,
# which conflicts with RPM Fusion's ffmpeg. Swap it out first so the install
# below doesn't fail; a no-op on bases that already carry RPM Fusion's ffmpeg.
# --allowerasing lets the swap pull out the matching lib*-free packages too.
if rpm -q ffmpeg-free &>/dev/null; then
  dnf5 swap --assumeyes --allowerasing ffmpeg-free ffmpeg
fi

dnf5 install --assumeyes \
  --exclude plasma-discover-snap \
  @development-tools \
  curl \
  davfs2 \
  diff \
  distrobox \
  ffmpeg \
  find \
  findmnt \
  fish \
  gcc-c++ \
  ghostty \
  git \
  gnupg2 \
  gpg \
  gstreamer1-plugin-dav1d \
  gstreamer1-plugin-libav \
  gstreamer1-plugin-openh264 \
  gstreamer1-plugins-bad-free \
  gstreamer1-plugins-base \
  gstreamer1-plugins-good \
  gstreamer1-plugins-ugly-free \
  heif-pixbuf-loader \
  pv \
  python-pip \
  python3-pip \
  rsync \
  snapd \
  snapd-selinux \
  syncthing \
  tailscale \
  toolbox \
  util-linux-user \
  wget \
  wireguard-tools \
  wl-clipboard

dnf5 clean all

systemctl --global enable syncthing.service
systemctl enable tailscaled.service
systemctl enable snapd.service
/usr/bin/ln -sf /var/lib/snapd/snap /
