# Tasks

## 1. Drop-in configs

- [x] 1.1 Create `containers/kinoite/overlay/etc/ssh/sshd_config.d/30-pq-kex.conf` and `containers/kinoite/overlay/etc/ssh/ssh_config.d/30-pq-kex.conf`, each containing exactly `KexAlgorithms mlkem768x25519-sha256,sntrup761x25519-sha512` plus a comment explaining the first-match-wins ordering before the Red Hat crypto-policy includes. Verify both files exist with that single setting.
- [x] 1.2 Copy the same two files into `containers/steamdeck/overlay/etc/ssh/...` (new overlay directory) and `containers/ci-runner/overlay/etc/ssh/...`. Verify all six files are byte-identical with `sha256sum` across the three overlays.
- [x] 1.3 Add a short "SSH post-quantum key exchange" section to `README.md` describing the enforced KEX list, the OpenSSH ≥ 9.0 interop requirement, and the per-host escape hatch (`ssh -oKexAlgorithms=...` / `~/.ssh/config`). Verify the documented override command is syntactically valid against `ssh -G`.

## 2. Build and verify images

- [ ] 2.1 Build `kinoite` and `ci-runner`; run `sshd -T | grep -i kexalgorithms` and `ssh -G localhost | grep -i kexalgorithms` in each and confirm the output is exactly `mlkem768x25519-sha256,sntrup761x25519-sha512`. Confirm `ciphers`/`macs`/`hostkeyalgorithms` are unchanged from the base crypto policy.
- [ ] 2.2 Build `steamdeck` and run the same `sshd -T` / `ssh -G` checks, confirming identical output and that `bootc container lint` still passes in all built images.
- [ ] 2.3 Build one kinoite-derived image (e.g. `workstation`) against the updated kinoite base and confirm both drop-ins are present and the effective KEX list matches, proving inheritance works without duplicating files.
- [x] 2.4 Confirm crypto-policy regeneration does not loosen the restriction: in a booted or containerized instance run `update-crypto-policies --set DEFAULT`, then re-check `sshd -T` / `ssh -G` output.

## 3. Live handshake test

- [x] 3.1 Start sshd in a throwaway container from a built image; connect from a second container with default settings and confirm the session establishes with `mlkem768x25519-sha256` (visible via `ssh -vv` or server `LogLevel VERBOSE` output).
- [x] 3.2 Negative test: connect with `-oKexAlgorithms=curve25519-sha256` and confirm the handshake fails with a key-exchange negotiation error, and that the client drop-in produces the same failure against a classical-only server unless a per-host override is supplied.
