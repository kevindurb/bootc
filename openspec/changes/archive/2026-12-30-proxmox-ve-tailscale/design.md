# Design

## Context

See proposal.md for motivation. The image (`containers/proxmox-ve/Containerfile`)
is a Debian-unstable-based bootc image whose apt setup already follows a
deliberate pattern: external repos are added with a keyring fetched over
HTTPS and pinned by sha256 at build time (`ADD --checksum=...`), recorded in
the README provenance table, and `systemctl enable` is used for services
that must start on boot. Tailscale is added the same way.

Relevant constraints:

- The base is Debian **unstable**; PVE packages come from a trixie suite
  with a Perl-only pin. Tailscale is self-contained (static-ish Go binaries
  plus a systemd unit) and has no Perl/ABI coupling, so no pinning is needed.
- The image has no cloud-init and no first-boot provisioning path; secrets
  must not be baked in. Enrollment is therefore an operator step.
- `/var` persists across boots/upgrades, so tailscaled state
  (`/var/lib/tailscale`) survives image updates and rollbacks. State is
  node-local, like everything else on `/var`.

## Goals / Non-Goals

**Goals:**

- `tailscale` + `tailscaled` installed from `pkgs.tailscale.com` (sid suite),
  key pinned by sha256 at build time.
- `tailscaled.service` enabled; daemon starts on boot, inert until enrollment.
- README documents the repo addition, the manual `tailscale up` step, the
  provenance/risk notes, and the top-of-file feature summary lists
  Tailscale among the image's shipped components.

**Non-Goals:**

- No auto-join (no auth key in the image, no first-boot enrollment unit).
- No subnet-router/exit-node/Tailscale-SSH configuration, no ACLs, no
  tailscaled config in `/etc/default` or elsewhere.
- No changes to networking (`vmbr0`/ifupdown2 stays authoritative);
  `tailscale0` coexists as a separate interface.
- No new CI or boot-test changes beyond documenting manual verification.

## Decisions

### D1. Official apt repo, `sid` suite — not Debian's `tailscale` package

Debian unstable carries a `tailscale` package, but it lags upstream and the
proposal explicitly calls for the official repo. Tailscale publishes a `sid`
suite (signed `InRelease`, verified reachable 2026-12-21), so the suite
matches the base rather than mixing in trixie. Alternatives considered:
`trixie` suite (works, but adds a second non-base suite for no benefit —
Tailscale packages have no trixie-specific dependencies) and manual binary
install from the static tarball (loses apt-based upgrades and signature
verification on every update).

### D2. Key pinned by sha256, like the PVE keyring

Fetch `https://pkgs.tailscale.com/stable/debian/sid.noarmor.gpg`
(dearmored keyring for `Signed-By:`) via `ADD --checksum=sha256:...` into
`/usr/share/keyrings/tailscale-archive-keyring.gpg`. As of 2026-12-21 the
sha256 is
`3e03dacf222698c60b8e2f990b809ca1b3e104de127767864284e6c228f1fb39`
(key fingerprint `2596A99EAAB33821 893C0A79 458CA832 957F5868`, Tailscale
Inc. package repository signing key). If the key ever rotates, the build
fails loudly and the checksum is updated deliberately — same posture as the
PVE keyring. The keyring is not secret; pinning is for tamper evidence, not
confidentiality.

### D3. Sources in deb822 `.sources` format, consistent with the rest of the image

```
Types: deb
URIs: https://pkgs.tailscale.com/stable/debian
Suites: sid
Components: main
Signed-By: /usr/share/keyrings/tailscale-archive-keyring.gpg
```

installed as `/etc/apt/sources.list.d/tailscale.sources`. `apt-get update`
then `apt-get install -y --no-install-recommends tailscale`. No pinning:
the Tailscale repo only carries Tailscale packages, so it cannot shadow
anything from Debian.

### D4. `tailscaled` enabled, not enrolled

`systemctl enable tailscaled.service` in the Containerfile. The unit starts
the daemon; without `tailscale up` the node advertises nothing and joins no
tailnet. Operator flow at deploy time (documented in README):

```
sudo tailscale up --advertise-tags=... (or plain `tailscale up`)
```

Auth keys, if used, are passed by the operator at that step (e.g. via
`file:` or stdin) and never enter the image. No `/run/tailscale-authkey`
mechanism like ci-runner — this image has no cloud-init or secrets
provisioning path, and inventing one is out of scope.

### D5. `/var` persistence is sufficient for tailscaled state

`/var/lib/tailscale` holds the node keys and persists across reboots,
upgrades, and rollbacks (bootc semantics), so a node enrolled once stays
enrolled across image updates. No tmpfiles.d or first-boot handling needed;
the package ships its own unit and state directory.

### D6. Placement in the Containerfile

Add the repo and install right after the PVE repo is configured and before
the `proxmox-ve` install (i.e., with the other apt-source setup, after the
`ca-certificates` step), so `apt-get update` runs are shared and the
`tailscale` install happens before the cleanup step that wipes
`/var/lib/apt/lists/*`. `tailscaled` is enabled alongside the existing
`systemctl enable` for PVE services.

## Risks / Trade-offs

- **Third apt repo in the build path** — a `pkgs.tailscale.com` outage or
  bad release can break or poison a build. → Key pinned by sha256; repo
  carries only Tailscale packages; lab-image rebuilds are deliberate anyway.
- **Key rotation breaks the build** — intentional (fail-closed); README
  records the current checksum and key fingerprint so it can be refreshed.
- **sid suite drift** — Tailscale only ships one build per release per
  distro series; sid vs trixie content is effectively identical today.
  → Accepted; revisit if Tailscale drops the sid dist (then switch the
  `Suites:` line to trixie, documented in README).
- **`tailscaled` running unenrolled** — harmless (no connectivity without
  `tailscale up`) but visible as an active service. → Documented in README;
  operators who don't want it can mask it.
- **PVE firewall/zone interplay** — `tailscale0` is unmanaged; PVE
  datacenter firewall defaults don't touch it. → Documented; no PVE config
  is changed by this change.

## Migration Plan

None — additive. Existing deployments pick up tailscale on their next
`bootc upgrade`; already-enrolled nodes (none exist yet) would keep state in
`/var/lib/tailscale`. Rollback: `bootc rollback` removes the package; the
node drops off the tailnet until re-enrolled after a future upgrade.

## Open Questions

- None. (Enrollment UX, if the operator later wants first-boot auto-join, is
  a separate change.)
