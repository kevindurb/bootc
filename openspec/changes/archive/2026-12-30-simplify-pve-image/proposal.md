## Why

The `proxmox-ve` image works but has accumulated fat: narration-style comments from an earlier task-driven workflow, a chrony installation inherited by convention rather than need (it drags in a local AppArmor override that exists only to work around this kernel's notify-path mediation), a duplicated apt/dpkg directory-prep block, and a README carrying a fully superseded verification section. None of this buys correctness or clarity; it all costs review time on every rebuild.

## What Changes

- **chrony removed.** Drop the `chrony` package, the `/etc/apparmor.d/local/usr.sbin.chronyd` override, and the `systemd-timesyncd` mask. The base image's default NTP client (systemd-timesyncd) is restored as-is.
- **Containerfile comments stripped to the non-obvious.** Keep comments only where they record a constraint the code cannot express (diversion rationale, why the vmlinuz copy/initramfs regen exists, why specific apt dirs are precreated). Remove task numbers, restated commands, and build-narrative.
- **Directory prep deduplicated.** The early `apt-get` preamble and the late FHS-repair block create overlapping paths (`/var/lib/apt/lists/partial`, `/var/cache/apt/archives/partial`, `/var/log/apt`, …). Collapse into one authoritative FHS-repair block; keep only what the first `apt-get update` strictly needs inline.
- **README trimmed.** Delete the superseded "Historical: verification of the pre-rebase image" section; condense duplicated cloud-init/seed prose; drop chrony mentions; keep the accepted-risks list current.
- No behavioral changes beyond the NTP swap and the spec delta below: same packages otherwise, same kernel handling, same boot flow, same lint result expected (modulo the removed AppArmor file).
- **Spec fix:** the `proxmox-ve-image` spec still requires the image to ship a `vmbr0` bridge, which contradicts the seed-provided networking design landed with cloud-init. This change MODIFIES that requirement to match reality.

Explicitly out of scope: the `debian-trixie` base (stays byte-comparable to upstream + documented deltas), Tailscale, the kernel purge/initramfs machinery (needed given the base ships a Debian kernel).

## Capabilities

### New Capabilities
- None

### Modified Capabilities
- `proxmox-ve-image`: the "PVE-native networking" requirement is updated — the image no longer ships a `vmbr0` bridge; networking is provisioned at first boot (seed or operator).

## Impact

- `containers/proxmox-ve/Containerfile` — comment purge, chrony/AppArmor/timesyncd removal, directory-prep dedup.
- `containers/proxmox-ve/README.md` — trim; chrony references removed.
- No interface, boot, or networking behavior changes beyond NTP client (chrony → systemd-timesyncd).
- Rebuild + boot test required to confirm: `bootc container lint` still passes, no unit pulls chrony, timesyncd is active, PVE services start.
