set dotenv-load

bootc_image_builder := "ghcr.io/osbuild/image-builder-cli:latest"
dist := "./dist"
fs := env_var_or_default("BOOTC_FS", "xfs")

default:
    @just --list

pre-commit-install:
    pre-commit install

# Build an install ISO for <target>, a bootc image ref; output goes to ./dist/<name>/
build-image target:
  #!/usr/bin/env bash
  set -euo pipefail
  if [ "$(id -u)" -ne 0 ]; then
    echo "error: run with sudo; the builder uses /var/lib/containers/storage" >&2
    exit 1
  fi
  target="{{target}}"
  name="${target##*/}"
  name="${name%%@*}"
  name="${name%%:*}"
  out="{{dist}}/$name"
  installer="localhost/iso-build:$name"
  mkdir -p "$out"
  podman pull "{{bootc_image_builder}}"
  # The payload is copied from local container storage into the ISO, so it must
  # be there and current.  Fall back to a local-only image that was never pushed.
  podman pull "$target" || podman image exists "$target"
  podman build --pull=always --platform linux/amd64 \
    --build-arg TARGET_IMG="$target" \
    -t "$installer" \
    -f containers/iso/Containerfile containers/iso
  podman run --rm -it --privileged \
    -v ./config.toml:/config.toml:ro \
    -v "$out":/output \
    -v /var/lib/containers/storage:/var/lib/containers/storage \
    "{{bootc_image_builder}}" \
    build bootc-generic-iso \
    --bootc-default-fs "{{fs}}" \
    --blueprint /config.toml \
    --arch x86_64 \
    --bootc-ref "$installer" \
    --bootc-installer-payload-ref "$target"

# Build a flashable SD-card image for the ha-assist voice satellite.
# Usage: sudo just build-ha-assist-image pi4|pi5
# Builds localhost/ha-assist for linux/arm64, assembles a raw image with
# image-builder (see containers/ha-assist/blueprint.toml), merges the pinned
# board UEFI firmware into the ESP, and compresses to dist/ha-assist/.
# Set ASSIST_SSH_KEY_FILE to override the SSH public key (default: ~/.ssh/id_ed25519.pub).
build-ha-assist-image target:
  #!/usr/bin/env bash
  set -euo pipefail

  target="{{target}}"
  case "$target" in
    pi4|pi5) ;;
    *) echo "error: target must be 'pi4' or 'pi5' (got: $target)" >&2; exit 1 ;;
  esac

  if [ "$(id -u)" -ne 0 ]; then
    echo "error: run with sudo; the builder uses /var/lib/containers/storage and loop devices" >&2
    exit 1
  fi

  # The invoking user's home (sudo resets HOME); allow override via env.
  invoker_home="$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)"
  key_file="${ASSIST_SSH_KEY_FILE:-$invoker_home/.ssh/id_ed25519.pub}"
  if [ ! -s "$key_file" ]; then
    printf '%s\n' \
      "error: SSH public key not found at: $key_file" \
      "" \
      "The image blueprint injects an authorized_key for the ha-assist user." \
      "Generate one or point ASSIST_SSH_KEY_FILE at an existing public key, e.g.:" \
      "" \
      "  ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519    # creates ~/.ssh/id_ed25519.pub" \
      "  ASSIST_SSH_KEY_FILE=~/.ssh/id_rsa.pub sudo -E just build-ha-assist-image $target" >&2
    exit 1
  fi
  ssh_pub_key="$(tr -d '\r\n' < "$key_file")"
  if ! grep -qE '^(ssh-ed25519|ssh-rsa|ssh-ed448|ecdsa-) ' <<< "$ssh_pub_key"; then
    echo "error: $key_file does not look like an OpenSSH public key" >&2
    exit 1
  fi

  repo_dir="$(pwd)"
  out="$repo_dir/{{dist}}/ha-assist"
  work="$(mktemp -d /var/tmp/ha-assist-build.XXXXXX)"
  loop=""
  cleanup() {
    [ -z "$loop" ] || losetup -d "$loop" 2>/dev/null || true
    rm -rf "$work"
  }
  trap cleanup EXIT
  mkdir -p "$out"

  echo "==> Building localhost/ha-assist for linux/arm64"
  podman build --pull=always --platform linux/arm64 \
    -t localhost/ha-assist "$repo_dir/containers/ha-assist"

  echo "==> Assembling blueprint for $target"
  python3 -c 'import sys; src, dst, key = sys.argv[1:4]; text = open(src).read(); assert "__SSH_PUBLIC_KEY__" in text, "blueprint.toml placeholder missing"; open(dst, "w").write(text.replace("__SSH_PUBLIC_KEY__", key))' \
    "$repo_dir/containers/ha-assist/blueprint.toml" "$work/blueprint.toml" "$ssh_pub_key"

  # Per-target disk layout: DOS/FAT16 ESP for pi4, GPT for pi5; rootfs is ext4.
  cat "$repo_dir/containers/ha-assist/disk-$target.toml" >> "$work/blueprint.toml"


  echo "==> Building raw image with image-builder (this takes a while)"
  podman pull "{{bootc_image_builder}}"
  podman run --rm --privileged \
    -v /var/lib/containers/storage:/var/lib/containers/storage \
    -v "$work":/work \
    "{{bootc_image_builder}}" \
    build raw \
    --bootc-ref localhost/ha-assist \
    --bootc-default-fs ext4 \
    --arch aarch64 \
    --blueprint /work/blueprint.toml \
    --output-dir /work \
    --output-name "ha-assist-$target"

  raw="$(find "$work" -maxdepth 1 -name '*.raw' -print -quit)"
  if [ -z "$raw" ]; then
    echo "error: image-builder did not produce a .raw image in $work" >&2
    exit 1
  fi

  # Merge the pinned board UEFI firmware into the ESP (first partition).
  if [ "$target" = "pi4" ]; then
    fw_url="https://github.com/pftf/RPi4/releases/download/v1.53/RPi4_UEFI_Firmware_v1.53.zip"
    fw_sha="ca9973e2a7a546b3df871cfb7382e656829114b6dfa424f40dc67cc90a217d88"
  else
    fw_url="https://github.com/worproject/rpi5-uefi/releases/download/v0.3/RPi5_UEFI_Release_v0.3.zip"
    fw_sha="2337df318845448ebcc8a6a587d15dccec44b54c665ece21250d2f6170732724"
  fi
  echo "==> Fetching UEFI firmware ($fw_url)"
  curl -fsSL -o "$work/firmware.zip" "$fw_url"
  echo "$fw_sha  $work/firmware.zip" | sha256sum -c -
  mkdir -p "$work/firmware"
  unzip -q "$work/firmware.zip" -d "$work/firmware"

  echo "==> Merging firmware into ESP"
  mkdir -p "$work/esp"
  loop="$(losetup -fP --show "$raw")"
  mount "${loop}p1" "$work/esp"
  cp -a "$work"/firmware/. "$work"/esp/
  sync
  umount "$work/esp"
  losetup -d "$loop"
  loop=""

  final="$out/ha-assist-$target.raw"
  echo "==> Compressing to $final.xz"
  mv "$raw" "$final"
  xz -T0 -f "$final"
  ( cd "$out" && sha256sum "ha-assist-$target.raw.xz" > "ha-assist-$target.raw.xz.sha256" )

  echo
  echo "Done: $out/ha-assist-$target.raw.xz"
  echo "Checksums: $out/ha-assist-$target.raw.xz.sha256"
  echo "Flash with: xzcat ha-assist-$target.raw.xz | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress"
  if [ "$target" = "pi4" ]; then
    echo
    echo "Note: a Pi 4 with a very old EEPROM (pre-2020) boots only from FAT/MBR"
    echo "      and may need 'rpi-eeprom-update -a' from a Raspberry Pi OS image"
    echo "      before it can boot this image."
  else
    echo
    echo "WARNING: Pi 5 support is EXPERIMENTAL. UEFI via worproject/rpi5-uefi;"
    echo "         some peripherals (e.g. RP1 devices, HATs) may not work."
  fi
