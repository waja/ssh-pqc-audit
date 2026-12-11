# SSH PQC Audit

Blackbox auditing of Post-Quantum Cryptography support in SSH servers.

## SSH integration test

The CI pipeline starts a disposable Alpine 3.25 container with OpenSSH 10.6p2.
The server configuration is bind-mounted from `.ci/ssh/sshd_config`, and
the test public key is mounted separately at runtime.

Run the same smoke test locally with Docker Compose and an OpenSSH client:

```sh
sh scripts/test-ssh-container.sh
```

The test checks that the server offers `mlkem768x25519-sha256`, then makes
a real key-authenticated SSH connection and executes a command. The smoke
test pins a classical KEX for compatibility with the runner's client; PQC
negotiation will be covered by a separate client-side test.
