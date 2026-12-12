# SSH PQC Audit

A black-box auditor for Post-Quantum Cryptography (PQC) support in SSH servers.

The project aims to assess SSH servers from an external scanner. It should reuse
mature tools and protocol implementations wherever practical; it is **not** an
attempt to implement a new SSH client or SSH protocol stack.

## Goals

- Inspect SSH algorithm capabilities visible during unauthenticated connections.
- Distinguish algorithms that are advertised from algorithms actually negotiated.
- Assess key exchange and server host authentication separately.
- Describe user-authentication capabilities only to the extent that the SSH
  protocol makes them observable without credentials.
- Produce machine-readable results that can be compared across scans.
- Keep scans non-invasive by default and require explicit opt-in for probes that
  attempt authentication-related interactions.

## Black-box boundaries

A remote unauthenticated scan can observe, subject to server behavior:

- Key-exchange algorithms advertised in the `SSH_MSG_KEXINIT` negotiation,
  separately from the SSH identification string.
- Host-key algorithms advertised by the server.
- The host-key algorithm and signature used in a completed key exchange.
- Authentication methods listed by the server after an authentication failure.

A remote scan **cannot** enumerate the server's `authorized_keys`, inspect local
host-key files, identify all keys configured for individual users, or prove which
user key would successfully authenticate. Those require server-side access or
a controlled authentication test with a known account and test key.

Public-key authentication has protocol-level probes, but their results are
context-dependent and may disclose account or key acceptance information. Such
probes must be optional, clearly labelled, and never run against targets without
authorization. The default scan must not submit credentials or attempt a login.

## Tooling strategy

Prefer existing, maintained tools and protocol implementations. Initial
candidates for evaluation include:

- [pqcutils / pqcscan](https://github.com/anvilsecure/pqcutils) for PQC-oriented
  transport and algorithm checks.
- [ssh-audit](https://github.com/jtesta/ssh-audit) for SSH algorithm and
  configuration analysis.
- [OpenSSH](https://www.openssh.com/) as a reference client for controlled
  negotiation tests.

These remain optional external tools, not fixed runtime dependencies. Their
capabilities, output formats, and limitations are compared in
[docs/tooling.md](docs/tooling.md), including controlled tests against the
disposable SSH server profiles. The current recommendation is to use
`ssh-audit` for offer inventory, OpenSSH as the negotiation reference,
`pqcscan` as an optional KEX advertisement cross-check, and `pqc` as a
signature-verification reference.

## Development

Python 3.13 or newer is the supported baseline.

Create a virtual environment and install the development dependencies:

```bash
python -m venv .venv
. .venv/bin/activate
python -m pip install --upgrade pip
python -m pip install -e ".[dev]"
```

Run the checks:

```bash
ruff check .
ruff format --check .
pytest
sh scripts/test-ssh-container.sh
```

## Dependency updates

Renovate manages Python and GitHub Actions dependencies. Its configuration
targets `development`, pins GitHub Actions to immutable commit digests, and
uses the dependency dashboard to coordinate updates. Dependency updates require
normal CI and review; no automatic merging is enabled by default.

## Branches and releases

- `development` is the default branch and integration target.
- `master` contains published stable releases only.
- Development changes enter through pull requests targeting `development`.
- Releases are prepared from `development` and merged into `master` only after
  publication, following the project's documented release process.

The project uses Semantic Versioning (MAJOR.MINOR.PATCH).

## Status

Early project setup. The existing-tool evaluation and initial controlled
interoperability tests are complete; no scanner implementation or stable
project output schema exists yet. See the
[open issues](https://github.com/waja/ssh-pqc-audit/issues) for the remaining
implementation plan.


## SSH integration test

The CI pipeline starts a disposable Alpine 3.25 container. The entrypoint
installs the OpenSSH server package from the Alpine 3.25 repositories when the
container starts, without pinning an exact OpenSSH patch release. The server
configuration uses `sshd_config` to include read-only drop-ins from
`/etc/ssh/sshd_config.d/`. Shared server settings live in
`sshd_config-common.conf`; each profile contributes only its
`KexAlgorithms` setting. The generated test public key is mounted separately
at runtime.

Run the same smoke test locally with Docker Engine, the Docker Compose plugin,
and an OpenSSH client that supports `mlkem768x25519-sha256`:

```sh
ssh -Q kex | grep -Fx mlkem768x25519-sha256
sh scripts/test-ssh-container.sh
```

The test runs two server profiles: a PQC-enabled profile that must complete a
real key-authenticated connection with `mlkem768x25519-sha256`, and a
classical-only profile that must reject an ML-KEM-only client proposal
specifically because no matching KEX exists, while still accepting a
`curve25519-sha256` connection. Both profiles execute a remote command after
successful negotiation. The negative test checks the SSH diagnostic so that
an unrelated connection failure cannot be mistaken for successful rejection.


### Scanner interoperability test

The CI pipeline also runs `scripts/test-ssh-scanners.sh` against both server
profiles using pinned versions of `pqcscan`, `ssh-audit`, and `pqc`.
This validates advertised KEX results, classical host-key fingerprint
collection, and `pqc`'s successful Ed25519 host-key signature verification.
The scanner test itself is unauthenticated; only the separate OpenSSH
negotiation smoke test uses the temporary test key. See
[docs/tooling.md](docs/tooling.md) for exact versions, commands, representative
JSON evidence, results, and remaining coverage gaps.
