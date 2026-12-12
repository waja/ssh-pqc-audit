# Existing tooling evaluation

**Status:** source-based evaluation, 2026-12-11. Functional interoperability tests against controlled SSH endpoints are still required before selecting a runtime dependency.

## Scope and terminology

The project targets unauthenticated, externally observable SSH server behavior. “Unauthenticated” means that no user credentials or private keys are supplied. It does not mean that every client must disconnect before sending an SSH service or credential-free `none` authentication request.

Keep these observations separate:

- **Advertised:** an algorithm appears in the server's `SSH_MSG_KEXINIT` proposal.
- **Selected:** an algorithm is chosen for a particular client proposal and server proposal.
- **Proved:** a key-exchange completes far enough to verify the server's signature over the exchange hash.
- **Presented key:** the server sends a public host-key blob. This alone does not establish that the signature was valid.

RFC 4253 defines the KEXINIT name-lists and their negotiation. A server's advertised list is not the same thing as the algorithm a particular client will select.

## Candidate comparison

### `pqcscan` from Anvil Secure `pqcutils`

- **Current release:** `pqcscan` 0.8.0 (2025-11-08). The repository's current manifest still identifies 0.8.0.
- **Platforms and installation:** Rust; binary releases for Linux, macOS, and Windows; can also be built with Cargo.
- **License:** BSD (see upstream repository).
- **SSH coverage:** connects to a target, exchanges identification strings, reads the server's `SSH_MSG_KEXINIT`, and classifies the advertised KEX algorithms using an embedded JSON registry. The registry includes standardized OpenSSH hybrids such as `mlkem768x25519-sha256`, `sntrup761x25519-sha512`, and `sntrup761x25519-sha512@openssh.com`, as well as experimental OQS names.
- **Important limitation:** the SSH result model contains the PQC and non-PQC KEX lists, but not the server's host-key algorithm list, despite parsing that list from KEXINIT. It does not perform a key exchange, retrieve a host key, or verify a host-key signature. It therefore measures advertisement only, not successful negotiation.
- **Structured output:** JSON scan files, plus HTML/CSV/XML report generation. The SSH result object has target, resolved address, error, PQC-supported flag, and PQC/non-PQC KEX lists. The schema is tied to the tool version; no separately versioned public schema contract was found.
- **Timeouts and errors:** the SSH implementation uses a 5-second identification-string timeout and a 10-second KEXINIT read timeout; connection timeout is configurable. A source-level concern: a KEXINIT read/parse failure is logged, but the final SSH result is still emitted with `error: null` and empty algorithm lists. Consumers could mistake an incomplete probe for a server with no PQC algorithms. The current reader also parses the first socket read as a complete KEXINIT packet, so packet fragmentation deserves a controlled test.
- **Authentication:** no user authentication or credentials; it stops after reading KEXINIT.
- **Assessment:** useful as a small independent KEX-advertisement cross-check and for batch inventory. Not sufficient as the primary source of SSH evidence, because it omits host-key offers and does not prove a KEX or signature.

Upstream: [pqcutils](https://github.com/anvilsecure/pqcutils), [pqcscan README](https://github.com/anvilsecure/pqcutils/blob/main/pqcscan/README.md), [SSH scanner implementation](https://github.com/anvilsecure/pqcutils/blob/main/pqcscan/src/ssh.rs), [release 0.8.0](https://github.com/anvilsecure/pqcutils/releases/tag/0.8.0).

### `ssh-audit`

- **Current release:** stable release 3.9.0 (2026-07-04); the upstream development branch identifies itself as 3.9.1-dev.
- **Platforms and installation:** Python; upstream documents Linux and Windows, with PyPI, Docker, Snap, and source installation. The development README lists Python 3.10–3.15; the latest stable release notes explicitly add Python 3.14, so Python 3.15 support should be treated as development-branch support until released.
- **License:** MIT.
- **SSH coverage:** parses server KEXINIT and reports KEX, host-key, cipher, MAC, compression, and banner information. Its algorithm database includes current OpenSSH hybrid KEX names such as `mlkem768x25519-sha256`, `sntrup761x25519-sha512`, `mlkem768nistp256-sha256`, and `mlkem1024nistp384-sha384`, plus several ML-DSA host-key names.
- **Host-key probing:** it reconnects and performs key exchanges to retrieve public host keys for supported host-key types, allowing it to report key sizes and fingerprints. However, the current host-key test table does not include ML-DSA host-key types. Its host-key test also chooses the first server-advertised KEX from a fixed set that the tool itself implements; that is a probe-specific choice, not necessarily the KEX a particular OpenSSH client would negotiate. Its KEX implementation map does not include the PQ hybrid KEX algorithms, so a server that only permits a PQ hybrid KEX will not get the same host-key retrieval coverage.
- **Structured output:** `-j` emits JSON. The schema includes banner, target, KEX and host-key offer arrays, cipher/MAC arrays, fingerprints, recommendations, and notes. JSON is useful, but there is no separate schema-version field; the project has changed JSON fields in past releases, so pin the tool version and test the parser.
- **Timeouts and exit codes:** default connection/read timeout is 5 seconds and can be overridden. Exit codes: 0 clean, 1 connection error, 2 warning, 3 failure, -1 unknown error.
- **Probe side effects:** standard server audit performs additional GEX and connection-rate checks. The rate test can be disabled with `--skip-rate-test`; use that flag for our conservative scanner. Do not use the explicit `--dheat` option: it performs a denial-of-service test and is out of scope.
- **Authentication:** server audit is unauthenticated; it does not need user credentials.
- **Assessment:** strongest ready-made baseline for algorithm offers, known-algorithm classification, policy information, and classical host-key fingerprints. It does not currently prove PQ hybrid KEX negotiation or retrieve ML-DSA host keys. It is a good optional external executable, not something to embed or treat as a stable library API.

Upstream: [ssh-audit](https://github.com/jtesta/ssh-audit), [release 3.9.0](https://github.com/jtesta/ssh-audit/releases/tag/v3.9.0), [JSON output implementation](https://github.com/jtesta/ssh-audit/blob/master/src/ssh_audit/ssh_audit.py), [host-key tests](https://github.com/jtesta/ssh-audit/blob/master/src/ssh_audit/hostkeytest.py).

### OpenSSH client utilities

- **Availability and license:** OpenSSH is widely packaged across Linux, BSD, macOS, and Windows distributions; upstream uses a permissive BSD-style license.
- **Local capability/configuration:** `ssh -Q kex` and `ssh -Q key` report algorithms supported by the local client, not the remote server. `ssh -G` reports the effective local client configuration for a destination.
- **Remote observation:** `ssh -vvv` exposes the peer's KEXINIT proposal and, after negotiation, debug lines for the selected KEX and host-key algorithm. This is valuable as a reference implementation because the selected values come from a real OpenSSH negotiation using that client's actual preferences.
- **Structured output:** debug output is human-oriented, not a stable machine-readable API. Parsing it in production would couple us to OpenSSH log wording and versions.
- **Authentication and safety:** OpenSSH can complete key exchange without providing credentials, then fail at authentication. A controlled invocation can disable public-key, password, keyboard-interactive, and GSSAPI authentication and run in batch mode. It may still send a credential-free `none` authentication request. `ssh-keyscan` can collect public host keys without login, but does not enumerate KEX offers or tell us which KEX was selected.
- **Assessment:** best reference for what a real OpenSSH client negotiates. Use it in functional tests and as an optional diagnostic, not as the source of the complete server offer inventory or as a parsed runtime API.

References: [OpenSSH legacy options](https://www.openssh.org/legacy.html), [OpenBSD ssh_config manual](https://man.openbsd.org/ssh_config), [OpenSSH KEX implementation](https://github.com/openssh/openssh-portable/blob/master/kex.c).

### `pqc` by Recursive Ascent

- **Current release:** 0.3.0 (2026-12-08).
- **Platforms and installation:** Rust; prebuilt macOS and Linux binaries for x86_64 and aarch64, Nix, or Cargo source build. The documented fleet collector supports Linux and macOS, not Windows.
- **License:** MIT.
- **SSH coverage:** broader than this project: local OpenSSH configuration and key inspection, fleet collection, plus active unauthenticated endpoint probes. The endpoint probe parses KEXINIT and records advertised KEX and host-key signature algorithms. It then performs a real key exchange for each of up to eight supported host-key types, verifies the server signature over the exchange hash, and closes before NEWKEYS. No authentication or credentials are sent.
- **Important limitations:** the active probe implements a fixed subset of KEX methods: `mlkem768x25519-sha256`, Curve25519, and NIST P-256/P-384/P-521 ECDH. It does not currently implement every advertised SSH hybrid, including the SNTRUP and alternative ML-KEM/NIST hybrids. It skips certificate, security-key, and WebAuthn host-key types, and caps host-key types at eight. The evidence model records KEXINIT algorithms as advertised; the selected KEX used internally for its proof is not exposed as a separate selected-algorithm fact in the inspected source.
- **Structured output and errors:** versioned JSON evidence, explicit coverage outcomes, timeouts, and a policy/reporting model. This is more mature than a simple scanner result, but its schema and policy model are designed for the broader `pqc` product.
- **Assessment:** a serious overlapping alternative and a useful implementation reference, especially for signature verification and explicit coverage semantics. It is not a narrow drop-in dependency: it has a broad product scope and currently implements its own SSH probe. Before considering reuse, compare its policy assumptions and probe coverage with our narrower requirements.

Upstream: [pqc](https://github.com/recursiveascent/pqc), [reference documentation](https://github.com/recursiveascent/pqc/blob/main/docs/reference.md), [SSH probe implementation](https://github.com/recursiveascent/pqc/blob/main/crates/pqc-core/src/collect/ssh.rs), [release 0.3.0](https://github.com/recursiveascent/pqc/releases/tag/v0.3.0).

## Recommended minimal toolchain

1. **Use `ssh-audit` as the initial offer inventory and algorithm-classification tool**, invoked as a pinned external executable with JSON output and `--skip-rate-test`. Treat its output as versioned input, validate it, and preserve the raw result for diagnostics.
2. **Use OpenSSH as the negotiation reference** in controlled tests. Capture both the server's advertised proposal and the selected KEX/host-key algorithm for a fixed client configuration. Do not make debug-log parsing a production contract yet.
3. **Keep `pqcscan` optional** as an independent advertisement cross-check, not a required runtime dependency.
4. **Keep `pqc` as a reference/alternative under evaluation**, not as a dependency at this stage. Its broader inventory and policy scope would pull this project beyond SSH-only auditing.
5. **Do not implement an SSH transport or KEX stack yet.** The current candidates can provide most of the baseline evidence. Revisit this only if controlled tests demonstrate that the required PQ-hybrid handshake proof cannot be obtained safely from an existing implementation.

## Gaps to validate or fill

- A machine-readable, versioned record that distinguishes each server-advertised algorithm from each algorithm selected by a defined client profile.
- Actual PQ-hybrid SSH KEX completion and server-signature verification, covering at least `mlkem768x25519-sha256` and `sntrup761x25519-sha512`; test other hybrid names only where a real implementation exists.
- Host-key offer versus presented key versus verified signature, including ML-DSA and hybrid host-key formats as implementations become available.
- Explicit partial/failed coverage: timeout, malformed/fragmented KEXINIT, unsupported KEX, and no common algorithm must never be reported as “no PQC support”.
- A bounded, predictable probe budget and documented connection count. Avoid denial-of-service or high-rate tests.
- A controlled test matrix for OpenSSH, Dropbear, and at least one implementation with PQC KEX enabled; include servers with classical-only, hybrid-plus-classical, hybrid-only, and deliberately incompatible proposals.

## Functional validation plan

A first disposable-server smoke-test pipeline is now included in the repository:

- `.ci/ssh/Dockerfile` uses Alpine 3.25; the entrypoint installs `openssh-server` from the Alpine 3.25 repositories when the container starts, without pinning an exact patch release.
- The entrypoint reports the installed OpenSSH version, generates ephemeral host keys, and validates the mounted server configuration. It does not impose an exact version check; the real client-side handshake test validates the required ML-KEM capability.
- `.ci/ssh/sshd_config` contains only an `Include /etc/ssh/sshd_config.d/*.conf` directive. The shared server settings are mounted as `00-common.conf`; the selected profile is mounted as `10-kex.conf` and contains only its `KexAlgorithms` override. All configuration files are read-only. A generated test public key is mounted separately and copied into the test account's `authorized_keys`.
- `scripts/test-ssh-container.sh` runs two disposable server profiles with Docker Compose: the PQC-enabled profile and a classical-only profile.
- The PQC-enabled profile must complete a key-authenticated connection with `mlkem768x25519-sha256` and execute a remote command.
- The classical-only profile must reject an ML-KEM-only client proposal specifically because no matching key-exchange algorithm exists, then successfully negotiate `curve25519-sha256` and execute a remote command.
- This validates actual negotiation rather than relying only on the server's advertised offer. Each profile is started in a separate container lifecycle; because OpenSSH is installed from the moving Alpine repository at startup, the test does not guarantee that both runs use an identical package build. The entrypoint logs the installed version for each run.
- No client configuration file is mounted or modified. The test uses `ssh -F /dev/null` and explicit options to avoid host-specific client configuration.

The workflow is defined in `.github/workflows/ssh-container.yml`. Its push trigger also runs on feature branches, so the container test can be exercised before merge. GitHub's `pull_request` trigger runs the workflow from the PR's merge commit, including when the workflow is introduced by that PR. To run the same smoke test locally, install Docker Engine with the Docker Compose plugin and an OpenSSH client whose `ssh -Q kex` output includes `mlkem768x25519-sha256`, then run:

```sh
ssh -Q kex | grep -Fx mlkem768x25519-sha256
sh scripts/test-ssh-container.sh
```

## Scanner interoperability results

The scanner checks are now exercised by `scripts/test-ssh-scanners.sh` against both disposable profiles. The CI job installs pinned versions of all three tools: `pqcscan 0.8.0` and `pqc 0.3.0` from release archives whose SHA-256 digests are checked, plus `ssh-audit 3.9.0` from PyPI. The test records the tool versions in the job log and validates the machine-readable output rather than relying on human-readable summaries.

Exact probe commands used for each profile (with a temporary output/database path):

```sh
pqcscan ssh-scan -t 127.0.0.1:2222 -o pqcscan.json
ssh-audit -jj --skip-rate-test 127.0.0.1:2222
pqc --db pqc.db 127.0.0.1:2222 --json
pqc --db pqc.db show snapshot SNAPSHOT_ID
```

Observed results:

- **PQC-enabled profile:** `pqcscan` and `ssh-audit` both reported `mlkem768x25519-sha256` in the server's advertised KEX list. `pqc` recorded the same KEXINIT offer and recorded an Ed25519 host key with `PROVED_POSSESSION`, meaning its handshake signature verification succeeded.
- **Classical-only profile:** all three tools reported the classical KEX offer and did not report ML-KEM as advertised. `pqc` again verified an Ed25519 host-key signature.
- **Independent negotiation control:** the existing OpenSSH smoke test completed a real authenticated connection using `mlkem768x25519-sha256` against the PQC profile. Against the classical-only profile, an ML-KEM-only proposal failed specifically with “no matching key exchange method found”, while a separate `curve25519-sha256` connection succeeded.

Representative structured evidence (volatile fields such as timestamps, addresses, fingerprints, and scan metadata omitted):

```json
// pqcscan 0.8.0
{
  "Ssh": {
    "error": null,
    "pqc_supported": true,
    "pqc_algos": ["mlkem768x25519-sha256"]
  }
}

// ssh-audit 3.9.0
{
  "kex": [
    {"algorithm": "mlkem768x25519-sha256"}
  ],
  "key": [
    {"algorithm": "ssh-ed25519"}
  ],
  "fingerprints": [
    {"hostkey": "ssh-ed25519", "hash_alg": "SHA256"}
  ]
}

// pqc 0.3.0 snapshot observations
{
  "role": "SSH_KEX",
  "facts": {
    "kind": "OFFER",
    "row": "ssh-kexinit",
    "selected": "ssh-kex:mlkem768x25519-sha256",
    "outcome": "ADVERTISED"
  }
}
{
  "role": "SSH_HOST_KEY",
  "facts": {
    "kind": "KEY",
    "algorithm": "ssh-key:ssh-ed25519",
    "binding": "PROVED_POSSESSION"
  }
}
```

Interpretation and limits:

- `pqcscan` makes one KEXINIT advertisement probe per target. It does not negotiate a KEX or verify a host-key signature. Its JSON result was validated for both positive and negative KEX advertisements; error-path semantics and fragmented KEXINIT handling remain open concerns from source review.
- `ssh-audit` inventories KEX and host-key offers and retrieves a classical Ed25519 fingerprint in this fixture. `--skip-rate-test` disables its connection-rate test. Its host-key probe uses KEX methods implemented by ssh-audit itself; it does not prove ML-KEM negotiation and cannot provide equivalent host-key coverage for a hybrid-only server.
- `pqc` records KEXINIT advertisements and performs a signature-verifying key exchange for each supported host-key type, capped at eight per endpoint, without sending authentication credentials. Its evidence model proves possession of the host key but does not expose the internally selected KEX as a separate negotiated-algorithm fact.
- The scanner checks are unauthenticated. The separate OpenSSH smoke test deliberately uses a temporary test key and executes a remote command only to verify that the negotiated connection works.
- These tests use one controlled Alpine OpenSSH implementation. Dropbear and other SSH implementations, hybrid-only servers, SNTRUP, alternative ML-KEM hybrids, ML-DSA host-key verification, malformed/fragmented packets, timeout paths, and exact per-tool connection counts remain follow-up coverage. No third-party systems are scanned.

The functional results support the current recommendation: use `ssh-audit` for broad offer inventory, OpenSSH as the real-negotiation reference, keep `pqcscan` as an optional independent KEX advertisement cross-check, and treat `pqc` as a valuable signature-verification reference rather than a runtime dependency. No custom SSH protocol stack is justified by these tests.
