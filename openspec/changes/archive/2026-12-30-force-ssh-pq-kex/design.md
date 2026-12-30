# Design

## Context

Fedora 44 images ship OpenSSH 10.2p1 / OpenSSL 3.5.9. Verified in the `fedora-bootc:44` base:

- `ssh -Q kex` lists `mlkem768x25519-sha256`, the other ML-KEM hybrids (`mlkem768nistp256-sha256`, `mlkem1024nistp384-sha384`), and `sntrup761x25519-sha512`; no PQ signature algorithms exist in `ssh -Q sig`.
- `/etc/ssh/sshd_config` has `Include /etc/ssh/sshd_config.d/*.conf` at the top. `40-redhat-crypto-policies.conf` includes `/etc/crypto-policies/back-ends/opensshserver.config` (KexAlgorithms currently: ML-KEM hybrids first, then curve25519/ECDH/DH fallbacks) and its own comment says overrides belong *before* it. `50-redhat.conf` sets auth/display options.
- Client: `/etc/ssh/ssh_config` includes `ssh_config.d/*.conf`; `50-redhat.conf` wraps `Include /etc/crypto-policies/back-ends/openssh.config` in `Match final all`.
- OpenSSH applies first-value-wins per keyword for both server and client, so a drop-in that sorts before the Red Hat files wins without editing them.
- No image ships SSH config today. Every target Containerfile already runs `COPY overlay/ /` (steamdeck needs its overlay dir created). CI build context is `./containers/<image>`, so files cannot be shared across image directories via `COPY`.

## Goals / Non-Goals

**Goals:**
- One small text drop-in per role (server/client), byte-identical across images.
- Zero edits to distro-owned files, zero Containerfile logic changes, zero CI changes.
- Build-verifiable: effective config is checkable with `sshd -T` / `ssh -G`.

**Non-Goals:**
- Restricting ciphers, MACs, or signature algorithms (no PQ signatures exist upstream; user explicitly scoped this out).
- Enabling/disabling sshd itself, or touching Kerberos/GSSAPI.
- The `iso` installer live environment and `dev-scripts`.
- Automating a live two-host handshake test in CI (kept as a manual verification step).

## Decisions

**Drop-in name `30-pq-kex.conf`, content a single `KexAlgorithms` line.**
`30-` sorts before `40-redhat-crypto-policies.conf` (sshd) and `50-redhat.conf` (ssh client), which is the documented override mechanism for both. Alternative considered: a custom `update-crypto-policies` subpolicy — rejected because it touches the shared policy back-ends for every application, requires regeneration to take effect, and is far more machinery than two static files.

**Allowlist `mlkem768x25519-sha256,sntrup761x25519-sha512`.**
Both are PQ hybrids (ML-KEM-768 and NTRU Prime respectively, each combined with X25519). ML-KEM is first as the NIST-standardized, OpenSSH-10 default; SNTRUP is kept because it is the only PQ KEX in OpenSSH 9.0–9.8, so older-but-PQ-capable clients still connect. Alternative considered: ML-KEM only (strictest) — rejected for needless interop loss. `sntrup761x25519-sha512@openssh.com` alias is intentionally omitted; OpenSSH lists it separately and it adds nothing for modern peers.

**Placement in three overlays, inherited everywhere else.**
`containers/kinoite/overlay/etc/ssh/...` covers kinoite + workstation/htpc/tablet/macbook/family-macbook through the `FROM ghcr.io/kevindurb/kinoite:latest` chain. `steamdeck` (bazzite) and `ci-runner` (fedora-bootc) each get their own copy. Alternative considered: publishing the drop-ins through the `dev-scripts` scratch image and `COPY --from` — rejected: dev-scripts is dev tooling, it introduces a build/publish ordering dependency, and the derived images would need Containerfile edits anyway. Three duplicated 2-line files beat a new distribution mechanism. Duplication risk is low and the content is meant to stay byte-identical.

**Client enforcement matches server enforcement.**
User decision. The drop-in is system-wide, so users still retain `-oKexAlgorithms=` and `~/.ssh/config` as per-host escape hatches (first-value-wins puts command line and user config ahead of the system file). README documents this.

## Risks / Trade-offs

- **Locked out of legacy hosts** → Documented per-host override (`ssh -oKexAlgorithms=curve25519-sha256 host` or `~/.ssh/config`); this is the intended BREAKING behavior, not a silent one.
- **Admin locked out of their own machine** if their ssh client is pre-9.0 → Mitigated by keeping SNTRUP (covers 9.0+) and by noting the requirement in README; physical/console access unaffected.
- **A future base image renumbers the Red Hat drop-ins** (e.g. adds `20-*.conf` setting KexAlgorithms) → Verification step greps effective `sshd -T`/`ssh -G` output after each build, so a regression is caught rather than assumed away.
- **File drift between the three copies** → Task list includes a byte-identical diff check across overlays.
- **sshd on kinoite-derived desktops may not be enabled** → Config is correct regardless; enabling sshd stays out of scope.

## Migration Plan

No migration: the files appear in newly built images and roll out on the next image build/boot. Rollback = revert the commit and rebuild; no state on disk is rewritten by the change itself.
