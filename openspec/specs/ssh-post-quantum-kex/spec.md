# ssh-post-quantum-kex Specification

## Purpose

Ensures every bootc image produced by this repository negotiates only post-quantum hybrid key exchange for SSH, in both server (sshd) and client (ssh) roles, closing the classical-key-exchange fallback left by the Fedora system crypto policy.

## Requirements

### Requirement: Server enforces post-quantum-only key exchange
The sshd configuration shipped in every server-capable image SHALL restrict `KexAlgorithms` to exactly `mlkem768x25519-sha256,sntrup761x25519-sha512`, in that preference order, so no classical key exchange is ever negotiated.

#### Scenario: Effective sshd configuration
- **WHEN** `sshd -T` is run inside a built image
- **THEN** `kexalgorithms` is exactly `mlkem768x25519-sha256,sntrup761x25519-sha512`

#### Scenario: Classical-only client is rejected
- **WHEN** a client offers only a classical key exchange (e.g. `curve25519-sha256`)
- **THEN** the sshd handshake fails with a key-exchange negotiation error

#### Scenario: Post-quantum client connects
- **WHEN** a client offering `mlkem768x25519-sha256` or `sntrup761x25519-sha512` connects with valid credentials
- **THEN** the session is established using the post-quantum hybrid exchange

### Requirement: Client enforces post-quantum-only key exchange
The system-wide ssh client configuration in the same images SHALL restrict `KexAlgorithms` to exactly `mlkem768x25519-sha256,sntrup761x25519-sha512`, so outbound connections never fall back to a classical key exchange.

#### Scenario: Effective ssh client configuration
- **WHEN** `ssh -G <host>` is run inside a built image with no user overrides
- **THEN** `kexalgorithms` is exactly `mlkem768x25519-sha256,sntrup761x25519-sha512`

#### Scenario: Outbound connection to legacy host fails
- **WHEN** the client connects to a server that supports only classical key exchanges and no per-host override exists
- **THEN** the connection fails with a key-exchange negotiation error

#### Scenario: Per-host override still works
- **WHEN** a user supplies `-oKexAlgorithms=...` or a `~/.ssh/config` entry for a legacy host
- **THEN** the client uses the user-supplied algorithms and can connect

### Requirement: Drop-ins take precedence over the system crypto policy
The PQ KEX restriction SHALL be delivered as OpenSSH drop-in files that sort before the Fedora crypto-policy includes (`40-redhat-crypto-policies.conf` for sshd, `50-redhat.conf` for ssh), so the restriction survives `update-crypto-policies` runs and package updates without modifying distro-owned files.

#### Scenario: Crypto policy regeneration does not loosen KEX
- **WHEN** `update-crypto-policies --set DEFAULT` is run on a booted system
- **THEN** the effective `kexalgorithms` for both sshd and ssh remain `mlkem768x25519-sha256,sntrup761x25519-sha512`

### Requirement: Coverage across published images
The drop-ins SHALL be present in the `kinoite`, `steamdeck`, and `ci-runner` image definitions. All images built `FROM ghcr.io/kevindurb/kinoite:latest` (`workstation`, `htpc`, `tablet`, `macbook`, `family-macbook`) SHALL inherit them without duplicating the files. The `iso` installer and `dev-scripts` images are out of scope.

#### Scenario: Inherited coverage
- **WHEN** any kinoite-derived image is built from the updated `kinoite` base
- **THEN** both drop-in files are present at `/etc/ssh/sshd_config.d/30-pq-kex.conf` and `/etc/ssh/ssh_config.d/30-pq-kex.conf`

### Requirement: No change to other cryptographic parameters
The change SHALL NOT alter `Ciphers`, `MACs`, `HostKeyAlgorithms`, `PubkeyAcceptedAlgorithms`, or GSSAPI settings; those remain governed by the system crypto policy. (OpenSSH 10.2 has no post-quantum signature algorithms, and the images use no Kerberos.)

#### Scenario: Other parameters unchanged
- **WHEN** the effective sshd configuration is inspected after the change
- **THEN** `ciphers`, `macs`, and `hostkeyalgorithms` match the values produced by the system crypto policy before the change
