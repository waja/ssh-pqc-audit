# Repository Instructions

The global instructions in
[waja/waja/AGENTS.md](https://github.com/waja/waja/blob/main/AGENTS.md) apply to
this repository. Read the current central file before making changes; do not
duplicate its general rules here.

## Project

SSH PQC Audit is an external, black-box auditor for SSH server Post-Quantum
Cryptography capabilities. Prefer established tools and protocol
implementations. Do not implement a custom SSH protocol stack unless a concrete
gap cannot reasonably be addressed by an existing maintained tool.

## Architecture and scope

- The scanner runs from an external audit host; scanned servers need no agent or
  local installation.
- The default mode is unauthenticated and non-invasive.
- Keep advertised algorithms, negotiated algorithms, and inferred support as
  distinct result fields.
- Assess key exchange and host authentication separately.
- Do not claim to know server-side host-key files, `authorized_keys`, or
  configured user keys from a black-box scan.
- Authentication-related probes that can test account/key acceptance must be
  opt-in, clearly documented, and used only against authorized targets.
- Preserve tool versions and enough raw evidence to make normalized findings
  auditable.

## Tooling

- Python 3.13+.
- Use `pyproject.toml` as the authoritative Python project and tool configuration.
- Reuse external tools through stable command-line interfaces or supported
  libraries after verifying their current capabilities and licensing.
- Keep runtime dependencies minimal. Development-only tools belong in the
  `dev` optional dependency group.
- Do not add a dependency solely for a hypothetical future feature.

## Validation

Run the repository checks documented in `README.md`:

```bash
ruff check .
ruff format --check .
pytest
sh scripts/test-ssh-container.sh
```

The SSH container smoke test requires Docker Engine with the Docker Compose
plugin and an OpenSSH client whose `ssh -Q kex` output includes
`mlkem768x25519-sha256`. Check the capability with:

```bash
ssh -Q kex | grep -Fx mlkem768x25519-sha256
```

The test starts a disposable Alpine SSH server and removes it when the test
finishes.

The optional scanner interoperability test is run with:

```bash
sh scripts/test-ssh-scanners.sh
```

It additionally requires `pqcscan 0.8.0`, `ssh-audit 3.9.0`, and `pqc 0.3.0`.
It runs only against the same disposable local SSH profiles and does not
authenticate to the test server.

Add focused tests for parsing, normalization, classification, and error handling
when those components are introduced. Tests must not require access to public
SSH servers; use deterministic fixtures or local test servers.

## Branches and releases

- `development` is the default branch and the target for normal pull requests.
- `master` is reserved for published stable releases.
- Use Semantic Versioning (MAJOR.MINOR.PATCH).
- Follow the release and merge requirements in the central instructions.
