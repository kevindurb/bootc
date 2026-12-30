# Design

## Context

See proposal.md for motivation. The image (`containers/proxmox-ve/Containerfile`)
is a Debian-trixie-based bootc/composefs hypervisor image. It ships a static
identity (`/etc/hostname` = `pve`, `/etc/hosts` mapping `pve` →
`192.168.100.2`) and a static ifupdown2 `vmbr0` in `/etc/network/interfaces`.
There is no first-boot provisioning path: deploying under a different
identity means editing the installed system by hand or rebuilding the image.

The guest image in this repository (`containers/guest/`, Fedora-based) already
demonstrates the intended pattern: install cloud-init, `systemctl enable
cloud-init.target`, and let a NoCloud seed drive per-clone identity. This
change brings the same pattern to the Debian/PVE image, adapted to its
ifupdown2 networking.

Relevant constraints:

- Networking is ifupdown2 (`/etc/network/interfaces` + `interfaces.d/`), not
  netplan or NetworkManager — the Debian base's netplan/systemd-networkd
  stack was purged deliberately, and PVE expects ifupdown-style management
  (`ifreload`).
- The shipped default bridge `vmbr0` (`bridge-ports none`, static
  `192.168.100.2`) must keep working for seedless installs.
- `/var` persists across reboots/upgrades/rollbacks (bootc semantics), and
  `/var/lib/cloud` is where cloud-init keeps its state.
- The image is lab/evaluation-grade; no secrets may be baked in (same posture
  as the Tailscale enrollment docs).

## Goals / Non-Goals

**Goals:**

- `cloud-init` installed from trixie and its boot chain enabled
  (`cloud-init.target`), so a NoCloud seed configures hostname/users/SSH
  keys/network at first boot.
- NoCloud is the only network datasource; without a seed the boot path is
  unchanged (no metadata probing, no network delay, default identity intact).
- cloud-init's network rendering targets ifupdown (`eni` renderer) so a
  seed-provided `network-config` lands in `/etc/network/interfaces.d/` and is
  honored by the shipped `interfaces` file's `source` line — no second
  network stack appears.
- README documents the seed workflow, the NoCloud-only default, and the
  interplay with the static `vmbr0` default.

**Non-Goals:**

- No change to the shipped `/etc/network/interfaces` (vmbr0 stays the static
  default for seedless installs).
- No change to PVE itself, the kernel, bootloader, or composefs layout.
- No auto-enrollment of anything (Tailscale stays operator-enrolled).
- No other cloud datasources (EC2, ConfigDrive, Metal…); no support for
  running as a generic cloud image elsewhere.
- No seed-injection machinery in CI (the boot test keeps passing its SSH key
  via `--root-ssh-authorized-keys` at `bootc install` time, which still
  works unchanged).

## Decisions

### D1. Debian's `cloud-init` package, enable `cloud-init.target`

Install `cloud-init` from trixie with `--no-install-recommends`, consistent
with the rest of the image's package installs. Enable `cloud-init.target`
(the pattern the guest image uses); the target pulls in
`cloud-init-local` → `cloud-init` → `cloud-config` → `cloud-final`. The
package units are wanted by the target, so one enable line suffices. No
`--no-install-recommends` exceptions are expected; if the build shows the
recommends are load-bearing (e.g. `netbase`), revisit rather than guess.

### D2. NoCloud-only datasource, no fallbacks beyond `None`

Ship `/etc/cloud/cloud.cfg.d/99-nocloud.cfg`:

```yaml
datasource_list: [NoCloud, None]
```

This confines ds-identify to the NoCloud source (CIDATA ISO,
`ds=nocloud[;s=<path>]` kernel args, or `/var/lib/cloud/seed/nocloud`) and
skips the entire metadata probing phase — important because the host is a
bare-metal hypervisor behind no metadata service, and the default probing
order would otherwise add timeouts and confusing log noise. `None` as the
terminal entry keeps behavior well-defined when no seed is present
(cloud-init marks itself disabled; no error, no hang). Alternatives
considered: leaving the Debian default list (probes EC2/config-drive/…,
slower boot, wider attack surface at boot) and disabling cloud-init entirely
until a seed appears (defeats first-boot provisioning).

### D3. ENI renderer for network config, pinned explicitly

Add to the same drop-in:

```yaml
network:
  renderers: [eni]
```

cloud-init's default renderer order on Debian already prefers `eni`, but
pinning it makes the choice explicit and immune to upstream default drift.
The ENI renderer writes `/etc/network/interfaces.d/50-cloud-init.cfg`
containing standard ifupdown stanzas, which the shipped
`/etc/network/interfaces` picks up via its existing
`source /etc/network/interfaces.d/*` line; ifupdown2 applies them with
everything else. Netplan/NetworkManager stay absent, preserving the
deliberately single network stack.

Interplay with the shipped vmbr0 default: if a seed carries
`network-config`, the rendered stanzas coexist with the static `vmbr0`
block. For a hypervisor the sane seed is usually a static vmbr0 on the real
NIC (or DHCP on the bridge), not DHCP on the physical port — the README will
say so explicitly, and note that the `bridge-ports none` placeholder in the
shipped file is what a seed-provided config is expected to replace or leave
as-is. cloud-init does not edit the main `interfaces` file, only
`interfaces.d/`; operators who want cloud-init to own the bridge should seed
the bridge stanza themselves. (A seed could also disable networking entirely:
`network: {config: disabled}`.)

### D4. No identity baked in; opt-in via seed only

The image keeps `pve`/`192.168.100.2` as the documented default. Seeds are an
operator artifact (generated with e.g. `cloud-localds`) holding
hostname/user/ssh_authorized_keys/(optionally network-config). This mirrors
the Tailscale posture: nothing secret is baked in, enrollment is a deploy-time
act. The image does not ship a seed-generation tool; `cloud-localds`/`genisoimage`
on the operator's workstation is enough, and can be installed ad hoc.

### D5. `/var/lib/cloud` persistence is the provisioning boundary

cloud-init state lives in `/var/lib/cloud`, which persists across reboots,
upgrades, and rollbacks (like `/var/lib/pve-cluster`), so first-boot identity
is applied once and then owned by the persisted state. Rollbacks do not
re-run provisioning against a different image. No tmpfiles.d or first-boot
service of our own is needed.

### D6. Verification: build + boot with and without a seed

Apply-phase verification: (1) build + `bootc container lint`; (2) QEMU boot of
the existing throwaway-variant pattern (static-interfaces overlay) unchanged;
(3) QEMU boot with a CIDATA ISO attached (`-drive ... media=cdrom`) carrying a
fixed hostname, a test user + SSH key, and try
(a) identity-only seed and (b) identity + network-config seed — assert
hostname, `authorized_keys`, and (for b) the rendered
`/etc/network/interfaces.d/50-cloud-init.cfg` and the applied stanza. Also
assert the no-seed boot reaches multi-user with the default `pve` hostname
and no failed units (this is what the existing boottest exercises, so the
common boot bar must stay green).

## Risks / Trade-offs

- **Seeded `vmbr0` conflicts with the shipped static stanza** — an operator
  who seeds `vmbr0` (or an enslaved NIC) while the static default still
  exists gets two configs for one interface. → Documented in README (seed a
  full replacement; both files are read, later source wins in ifupdown2
  semantics is not guaranteed — the reliable path is to edit the interfaces
  file or seed the bridge on the same names). Accepted: lab image, explicit
  operator action.
- **`growpart`/`resizefs` on a composefs root** — cloud-init's growpart may
  fail or no-op on the composefs/verity root. → Non-fatal (cloud-init logs
  and continues); NM/growth is bootc's job. If noisy in verification, set
  `growpart: {mode: off}` in the drop-in — check the boot log during
  verification and only add if needed.
- **cloud-init masks or shadows the intended static default** — if a seed
  sets a hostname but the operator expected `pve`. → Expected behavior; the
  seed is explicit operator input, and the README states precedence
  (seed > image default).
- **Duplicated cloud-init state after rebase** — a rollback after first-boot
  provisioning keeps `/var/lib/cloud`, which references paths/users from the
  provisioned boot. → cloud-init treats existing state as "already run";
  no re-provisioning occurs. Documented as intended.
- **Trixie package drift** — `cloud-init` version moves with trixie point
  releases. → Same accepted posture as the rest of the image (rebuild after
  point releases).

## Migration Plan

None — purely additive. Existing deployments pick up cloud-init on the next
`bootc upgrade`; with no seed present their boot behavior is unchanged. A
deployment that wants seeded identity rebuilds its disk with a CIDATA ISO
attached at first boot (or applies config by hand as today).

## Open Questions

- Should the CI boottest grow a seed variant (build a CIDATA ISO in the
  workflow, attach as a CD-ROM, assert hostname/SSH)? Leaning no for this
  change (keeps the shared workflow untouched); local QEMU verification in
  the apply phase is sufficient, and a seed-capable boot leg can be a
  follow-up if wanted.
