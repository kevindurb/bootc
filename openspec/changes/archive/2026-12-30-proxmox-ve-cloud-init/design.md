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
- PVE requires the node hostname to resolve locally at every boot; the
  baked `pve` → `192.168.100.2` mapping stops being valid the moment a seed
  sets a different hostname — the seed must supply a replacement entry.
- `/var` persists across reboots/upgrades/rollbacks (bootc semantics), and
  `/var/lib/cloud` is where cloud-init keeps its state.
- The image is lab/evaluation-grade; no secrets may be baked in (same posture
  as the Tailscale enrollment docs).

## Goals / Non-Goals

**Goals:**

- `cloud-init` installed from trixie and its boot chain enabled
  (`cloud-init.target`), so a NoCloud seed configures hostname/users/SSH
  keys/network at first boot.
- NoCloud is the only network datasource; without a seed the boot path runs
  unattended and never probes external metadata services. (A seed is
  required; without one the boot does not complete networking — see D8.)
- cloud-init's network rendering targets ifupdown (`eni` renderer) so a
  seed-provided `network-config` lands in `/etc/network/interfaces.d/` and is
  honored by the shipped `interfaces` file's `source` line — no second
  network stack appears, and `vmbr0` has exactly one definition (the seeded
  one).
- The seeded hostname resolves locally: `manage_etc_hosts: localhost` plus a
  seed-supplied `/etc/hosts` entry (verified by `getent hosts $(hostname)`).
- README documents the seed workflow, the NoCloud-only default, and the fact
  that networking is seed-provided.

**Non-Goals:**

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
no_ssh_fingerprints: true
manage_etc_hosts: localhost
cloud_init_modules:
  - seed_random
  - bootcmd
  - write-files
  - disk_setup
  - mounts
  - set_hostname
  - update_hostname
  - update_etc_hosts
  - ca-certs
  - rsyslog
  - users-groups
  - ssh
```

This confines ds-identify to the NoCloud source (CIDATA ISO,
`ds=nocloud[;s=<path>]` kernel args, or `/var/lib/cloud/seed/nocloud`) and
skips the entire metadata probing phase — important because the host is a
bare-metal hypervisor behind no metadata service, and the default probing
order would otherwise add timeouts and confusing log noise. `None` as the
terminal entry keeps behavior well-defined when no seed is present (cloud-init
marks itself disabled; it does not hang on probing, and it never writes a
fallback network config *by itself* — see D3 for what the fallback actually
does). Alternatives considered: leaving the Debian default list (probes
EC2/config-drive/…, slower boot, wider attack surface at boot) and disabling
cloud-init entirely until a seed appears (defeats first-boot provisioning).

The drop-in deliberately sets **no** `network:` key. Any top-level `network:`
mapping — including `network: {renderers: [eni]}` — is parsed by
`_find_networking_config` as *the network configuration itself* (source
SYSTEM_CFG), which (a) fails schema validation (`Unknown network config
version: None`), failing every stage, and (b) would shadow a seed's own
network-config. Renderer selection needs no configuration: `eni` is the
first entry in cloud-init's default renderer priority list and is available
(ifupdown2 present). Pinning `eni` via the config key is both unnecessary
and harmful.

`growpart`/`resizefs` are removed from `cloud_init_modules`: the root is
composefs, which cannot be resized in place; both modules only failed
noisily on every boot. `no_ssh_fingerprints` avoids a hard `getpwnam()`
crash for the compiled-in default user `debian`, which does not exist in
this image.

### D3. ENI renderer for network config; the image ships no bridge

No renderer pinning is needed or wanted (see D2). cloud-init's default
renderer order on Debian is `eni` first, and `eni.available()` is true here
(ifupdown2 installed, `/etc/network/interfaces` present), so the ENI renderer
is selected automatically. It writes `/etc/network/interfaces.d/50-cloud-init`
(note: **no file extension**) containing standard ifupdown stanzas, picked up
by the shipped `/etc/network/interfaces` via its `source` line; ifupdown2
applies them with everything else. Netplan/NetworkManager stay absent,
preserving the deliberately single network stack.

The ENI renderer's contract was verified empirically on cloud-init 25.1:

- Member NICs of a bridge **must** be declared under `ethernets:`
  (`dhcp4: false`), otherwise the member parses to an interface object with
  `type: None` and the renderer crashes with `KeyError`.
- `gateway4` renders as an ifupdown-native `gateway` line and works; `routes:`
  renders as `post-up route add default gw …` which silently does nothing
  (the image ships no `net-tools`). `gateway4` is deprecated upstream
  (removal slated for cloud-init 27.4) — accepted knowingly and documented
  in the README example.
- `bridge_fd: 0` is silently dropped by the renderer (falsy values skipped),
  so `forward-delay: 0` is omitted from the example.
- The renderer also emits a loopback stanza into `50-cloud-init`, which
  duplicates the shipped `lo` stanza; ifupdown2 tolerates it (a harmless
  `duplicate interface lo` warning).

The shipped `/etc/network/interfaces` keeps only `lo` and the `source`
line — **the static `vmbr0` stanza is removed**. Keeping it would produce
two `vmbr0` definitions (duplicate stanzas whose merge order is not something
to rely on) or force operators back to hand-editing the main file — the
exact manual step this change exists to eliminate.

The seed is the single source of truth for `vmbr0`. For a hypervisor the
sane seed is a static `vmbr0` on the real NIC:

```yaml
# network-config
version: 2
ethernets:
  eno1:
    dhcp4: false
    dhcp6: false
bridges:
  vmbr0:
    interfaces: [eno1]
    addresses: [192.168.42.31/24]
    gateway4: 192.168.42.1
    parameters:
      stp: false
```

A seed with `network-config: {config: disabled}` manages no networking
(used for identity-only seeds); a seed with no `network-config` file at
all triggers cloud-init's DHCP fallback, which does not complete under the
image's AppArmor policy (see Risks) — such seeds are unsupported; identity
seeds should carry `config: disabled`.

### D4. No identity baked in; opt-in via seed only

The image keeps `pve` as the seedless-default hostname; the baked
`pve` → `192.168.100.2` hosts entry and the bridge are removed. Seeds are an
operator artifact (generated with e.g. `cloud-localds`) holding
hostname/user/ssh_authorized_keys/network-config/`/etc/hosts` lines. This
mirrors the Tailscale posture: nothing secret is baked in, enrollment is a
deploy-time act. The image does not ship a seed-generation tool;
`cloud-localds`/`genisoimage` on the operator's workstation is enough, and
can be installed ad hoc.

### D5. `/var/lib/cloud` persistence is the provisioning boundary

cloud-init state lives in `/var/lib/cloud`, which persists across reboots,
upgrades, and rollbacks (like `/var/lib/pve-cluster`), so first-boot identity
is applied once and then owned by the persisted state. Rollbacks do not
re-run provisioning against a different image. No tmpfiles.d or first-boot
service of our own is needed.

### D6. `/etc/hosts`: `manage_etc_hosts: localhost` + seed-supplied node line

PVE requires the node hostname to resolve to the node's IP at every boot —
`pve-cluster` fails to establish quorum state otherwise. Options:

- `manage_etc_hosts` unset/`false` (cloud-init default): loopback boilerplate
  from the image stays, but the seeded hostname never resolves → broken.
- `true`: cloud-init rewrites `/etc/hosts` wholesale and invents the
  hostname→IP line itself, picking an address it can determine (typically the
  primary egress address; on a multi-homed bridge host that can be the wrong
  interface, and the choice is opaque and version-dependent). It also
  discards entries it doesn't know about.
- `localhost`: cloud-init manages only the loopback lines and leaves the
  rest of the file alone. Deterministic, no address guessing.

This change ships `localhost` (in the D2 drop-in) and requires the **seed**
to add the node line, e.g. via `write_files`:

```yaml
write_files:
  - path: /etc/hosts
    append: true
    content: |
      192.168.42.31 stage-pve-01
```

(`append: true`, so the image's loopback entries are preserved.) The baked
`pve` → `192.168.100.2` line is removed from the image (the address no
longer exists with the bridge dropped). Verification (D7, tasks 3.3/3.4) asserts
`getent hosts "$(hostname)"` returns the seeded IP.

### D7. Verification: build + boot with and without a seed

Apply-phase verification, all performed on the arm64 build under QEMU
(HVF-accelerated):

1. Build + `podman run --rm localhost/proxmox-ve-cinit-test bootc container
   lint` — 12 checks pass (only the usual non-fatal Debian-package warnings).
2. **Seedless boot** (arm64 overlay pointing at the QEMU NIC + an overlay
   drop-in disabling cloud-init networking, mirroring CI): reaches
   multi-user, hostname is the image default `pve`, `ip addr` shows no
   external interface (cloud-init applies nothing), `/etc/hosts` carries the
   loopback lines plus cloud-init's `127.0.1.1 pve` addition, no unit fails,
   `cloud-init status` reports `done` with no errors. (The bare image
   without the overlay boots into `networking.service` stalling on the
   AppArmor-blocked dhclient — the documented unsupported case. The CI
   boot-test leg therefore runs with the overlay.)
3. **Identity-only seed** (hostname, test user + SSH key, `/etc/hosts`
   line, `network-config: {config: disabled}`): boots, SSH with the seeded
   key, `getent ahostsv4 $(hostname)` returns both `127.0.1.1` (cloud-init's
   addition) and the seeded address, `interfaces.d/` stays empty,
   `pve-cluster`/`pveproxy`/`pvedaemon`/`pvestatd` all active.
4. **Bridge seed** (`network-config` with `bridges.vmbr0` + `ethernets`):
   renders `/etc/network/interfaces.d/50-cloud-init` with correct ENI
   stanzas, `vmbr0` comes up with the seeded address and default route,
   SSH reachable, `getent ahostsv4` returns the seeded address.

### D8. No seed-detection guard in the image

An earlier iteration shipped a small ExecStartPre guard that wrote
`network: {config: disabled}` at boot whenever no NoCloud seed was
detected (read from ds-identify's `/run/cloud-init/cloud.cfg`), so that
seedless boots came up loopback-only instead of hanging on a doomed DHCP
fallback. It worked (verified: clean `status: done`, loopback-only, no
dhclient) but was dropped at the owner's direction: the no-seed path is not
supported, and the guard added a runtime moving part (and a subtle
dependency on ds-identify internals) for a case nobody wants to support.
Consequences, accepted deliberately:

- Booting with no seed leaves `networking.service` stuck on the DHCP
  fallback (AppArmor blocks dhclient); cloud-init still reaches `done` for
  the non-network stages but the boot never completes networking.
- The CI boot test does not rely on this: it carries a static NIC overlay
  and a `90-boottest-no-network.cfg` drop-in disabling cloud-init
  networking.
- `manage_etc_hosts: localhost` is kept: harmless, and required for seeded
  nodes (seed owns the node line).

## Risks / Trade-offs

- **Seedless boot does not come up networking** — with the static vmbr0
  removed, and with DHCP unavailable to the in-image dhclient (AppArmor
  denies the socket it needs), a seedless boot stalls in
  `networking.service` forever. This is a deliberate non-goal: the seed is
  the contract. The overlay-based boot test (static NIC + a drop-in
  disabling cloud-init networking) is the supported way to boot without a
  seed. → Documented in README and in the boot test fixture; the no-seed
  path is not otherwise supported.
- **Seed without an `/etc/hosts` node line** — pve-cluster fails to resolve
  the node hostname and won't form quorum. → `manage_etc_hosts: localhost`
  keeps loopback intact; README's seed template includes the `write_files`
  stanza; verification asserts `getent hosts "$(hostname)"`.
- **Existing deployments lose vmbr0 on upgrade** — the shipped
  `interfaces` file changes under local edits (deployments edited it in
  place per the old README). The 3-way `/etc` merge surfaces this as a file
  conflict at upgrade time, or silently drops vmbr0 if only the image side
  changed. → Pre-upgrade note in the README migration section: back up
  `/etc/network/interfaces`, re-create the vmbr0 stanza in `interfaces.d/`
  (or via seed) before rebooting into the new image.
- **`growpart`/`resizefs` on a composefs root** — cloud-init's growpart may
  fail or no-op on the composefs/verity root. → Both modules are removed
  from `cloud_init_modules` in the drop-in; boot logs are clean.
- **cloud-init masks or shadows the expected default hostname** — if a seed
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

Not purely additive. Fresh installs are unaffected by the vmbr0 removal
(the seed defines networking). An **existing** deployment that upgrades into
this image loses the shipped vmbr0 block: the stock `/etc/network/interfaces`
drops the stanza, and nodes whose operators edited that file per the old
README will hit a 3-way `/etc` merge conflict at upgrade time, or lose the
bridge silently if the merge takes the image version. Before rebooting into
the new image: back up `interfaces`, then ensure the bridge config lives in
`/etc/network/interfaces.d/` (or a seed's `write_files`). Everything else is
additive: existing deployments pick up cloud-init on the next
`bootc upgrade`; with no seed present, cloud-init self-disables and
networking is unchanged *if* the operator preserved their vmbr0 config as
described above.

The staging and production installs (homelab repo, `stage-2-staging-cluster`)
are greenfield and should build their ISO **after** this change lands; their
per-node identity comes from seeds, and their tasks 1.4/2.1/2.2 assume this
image behavior.

## Open Questions

- Should the CI boottest grow a seed variant (build a CIDATA ISO in the
  workflow, attach as a CD-ROM, assert hostname/SSH)? Leaning no for this
  change (keeps the shared workflow untouched); local QEMU verification in
  the apply phase is sufficient, and a seed-capable boot leg can be a
  follow-up if wanted.
