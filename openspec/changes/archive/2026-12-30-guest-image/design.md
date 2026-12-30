## Context

This repo builds bootc images for the homelab's Fedora-based machines. The
homelab is migrating from k8s to Proxmox VE and decided its service guests
will be **bootc VMs** booted from a standard image — the same delivery model
as the nodes (`proxmox-ve`), one repo, one pipeline. The Proxmox VE image
cannot serve as the guest image (it carries the whole hypervisor stack), and
no guest image exists yet. The homelab repo's CI needs an artifact it can
pull, boot in QEMU, and converge with Ansible before any hardware exists;
the PVE clones made from this image are the eventual same artifact.

Precedent for an image of exactly this kind: `ha-assist`
(`quay.io/fedora/fedora-bootc:44`, Fedora 44, headless appliance) — same
pattern, different role.

## Goals / Non-Goals

**Goals:**
- One headless Fedora-bootc image, published as `ghcr.io/kevindurb/guest`,
  bootable by PVE (bootc install) and by the homelab CI (qemu + cloud-init
  seed).
- Per-clone identity via cloud-init NoCloud seed: hostname, network, SSH key.
  No per-guest image builds.
- Everything needed for a quadlet-based service guest is present
  (`podman`, `tailscale`, `chrony`, `qemu-guest-agent`, `openssh-server`).
- Ansible-convergable over plain SSH with no packages added at converge time.

**Non-Goals:**
- No applications. No app config, no quadlets, no users beyond what Fedora
  ships, no Tailscale enrollment (per-node state, done at converge time).
- No custom kernel, no SELinux policy changes, no COPR repos.
- No cloud-init *data* in this repo (seeds are created by PVE / CI per clone).
- No ARM build; x86_64 only, like the rest of the repo's images.
- No boot-smoke workflow here; the homelab CI is the boot test (it boots
  this exact image for every playbook run). A duplicate QEMU job in this
  repo is explicitly rejected to avoid double maintenance.

## Decisions

1. **Base: `quay.io/fedora/fedora-bootc:44`** (floating on Fedora 44,
   refreshed by weekly rebuilds, same as `ha-assist`).
   *Over* debian-trixie: guests inherit the Fedora/FCOS operational model
   the rest of the estate already uses; quadlet + SELinux semantics are
   native; no cross-family divergence between drone-04 and guests.
   *Over* `fedora-bootc:latest`: pinned major matches repo convention and
   makes the weekly rebuild cadence meaningful.

2. **Thin image; Ansible owns everything mutable.** Packages baked in are
   exactly what every guest needs before Ansible can do anything:
   - `openssh-server` — Ansible's transport (key auth, no passwords)
   - `cloud-init` — per-clone identity from a NoCloud seed
   - `podman` — runs every service via quadlets
   - `tailscale` (Fedora's package) — tailnet join at converge time
   - `qemu-guest-agent` — PVE graceful shutdown, fs-freeze for vzdump
   - `chrony` — time sync (Kerberos/TLS/log correlation need it)
   Everything else is configuration, not packages, and belongs to the
   homelab repo. If a playbook ever needs a package this image lacks, the
   fix is an image change here — that is the point of the model.

3. **No Tailscale enrollment at build.** `tailscaled` is enabled but never
   `up`'d in the image; enrollment is per-guest state (key + tags) applied at
   provision/converge time. CI runs with Tailscale enrollment disabled
   entirely (no auth material in GitHub).

4. **No users, no authorized_keys, no root password baked in.** Identity
   arrives via the cloud-init seed. Fedora's default sshd config
   (key-based, root disallowed or key-only per Fedora cloud defaults) is
   kept as-is; the seed delivers the key.

5. **Wire into `build.yml` + `reusable-build.yml`, cosign-signed**, exactly
   like the other images: `changes` filter entry, `guest` job, standard
   `latest`/dated/`sha` tags. Homelab CI tracks `:latest` deliberately —
   a bad weekly rebuild failing homelab CI is the desired tripwire, not a
   reason to pin.

6. **Disk sizing is a provisioning concern, not an image concern.** bootc
   has no runtime root-filesystem growth; guests get a fixed, comfortable
   zvol size at creation time (homelab picks it; 16 GiB default there).
   The image neither grows partitions nor carries a growpart unit.

7. **Bootc upgrades, not in-place mutation.** No auto-update service.
   Upgrades are deliberate: rebuild → `bootc upgrade` on the guest → reboot,
   sequenced by homelab Ansible, one guest at a time, with `bootc rollback`
   as the escape hatch. Same posture as the PVE nodes.

8. **`bootc container lint` runs at build time** (repo convention) but no
   QEMU boot test lives here; see Non-Goals.

## Risks / Trade-offs

- [Floating fedora-bootc base breaks a weekly build] → same accepted risk as
  every image in this repo; builds are weekly, consumers pin nothing but
  `latest` knowingly; dnf repos are Fedora's, stable.
- [composefs root is read-only; a playbook tries to install a package] →
  fails loudly, by design. Mitigation: homelab CI converges the real playbook
  set against this image on every PR, so the failure surfaces in CI, not on a
  live guest.
- [cloud-init behavior drift across Fedora releases] → seed format is stable
  (NoCloud); the weekly rebuild + homelab CI boot exercise it end to end.
- [Fedora kernel vs PVE]: stock Fedora kernel, everything works; unlike the
  PVE node there is no unsigned-kernel problem (Secure Boot simply stays off
  everywhere in this estate).
- [Image is only useful with the homelab repo] → acceptable; it exists for
  this consumer and says so in its README.

## Migration Plan

None — new image, no consumers yet. Rollout is: image merges → published →
homelab change (`ci-tested-playbooks`) goes green against it → homelab
staging clones become guests. Rollback: stop publishing / delete the image;
nothing else depends on it yet.

## Open Questions

- Exact default zvol size for guests (homelab-side decision; 16 GiB assumed).
- Whether `firewalld` ships in the base (it does in fedora-bootc) and stays
  running — decided at image build time; lean keep-default, Ansible opens
  nothing on the host firewall because all ingress is tailnet-only via
  `tailscale serve`.
