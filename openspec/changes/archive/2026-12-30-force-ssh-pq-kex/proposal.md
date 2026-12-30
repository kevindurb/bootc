# Proposal

## Why

The Fedora 44 images ship OpenSSH 10.2p1 with a system crypto policy that *prefers* the ML-KEM hybrid key exchange but still accepts classical algorithms (curve25519, NIST ECDH, DH group14+). That leaves SSH connections downgradeable to non-PQ key exchange, exposing recorded sessions to harvest-now-decrypt-later attacks. No image currently ships any SSH configuration of its own, so enforcing post-quantum-only KEX must be added explicitly.

## What Changes

- Add a server drop-in `/etc/ssh/sshd_config.d/30-pq-kex.conf` setting `KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512` — both are post-quantum hybrid exchanges; the SNTRUP entry preserves interop with OpenSSH 9.x clients that lack ML-KEM.
- Add a matching client drop-in `/etc/ssh/ssh_config.d/30-pq-kex.conf` so outbound SSH is also PQ-only.
- Ship both drop-ins in `containers/kinoite/overlay` (inherited by `workstation`, `htpc`, `tablet`, `macbook`, `family-macbook`), `containers/steamdeck/overlay`, and `containers/ci-runner/overlay`. The `iso` installer live environment and `dev-scripts` are excluded.
- **BREAKING**: SSH connections — inbound and outbound — that cannot negotiate one of the two PQ KEX algorithms now fail. Outbound SSH to legacy hosts (old appliances, pre-9.0 OpenSSH) requires an explicit per-host override such as `ssh -oKexAlgorithms=...` or a `~/.ssh/config` entry.
- Document the policy and the legacy-host escape hatch in `README.md`.

Ciphers, MACs, host-key/user-auth algorithms, and GSSAPI KEX are intentionally untouched: OpenSSH 10.2 has no post-quantum signature algorithms, and these images use no Kerberos.

## Capabilities

### New Capabilities
- `ssh-post-quantum-kex`: All bootc images enforce post-quantum-only SSH key exchange for both the sshd server and the ssh client, overriding the classical fallbacks in the system-wide crypto policy.

### Modified Capabilities
<!-- None: no existing specs under openspec/specs/. -->

## Impact

- **Images**: `kinoite` (and the five kinoite-derived images), `steamdeck`, `ci-runner`. No `Containerfile` changes — all already `COPY overlay/ /`; `steamdeck` needs a new overlay directory.
- **New files**: six drop-in `.conf` files across three overlay directories.
- **Docs**: `README.md` gains a short SSH post-quantum section.
- **CI**: existing `reusable-build.yml` flow unchanged; verification is via build-time/lint and manual `sshd -T` / `ssh -G` checks plus a live PQ connect test.
- **Interop**: OpenSSH ≥ 9.0 required on both ends (≥ 9.9/10 for ML-KEM); anything older can no longer connect or be connected to by default.
