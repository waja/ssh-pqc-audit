#!/usr/bin/env python3
"""Assert scanner observations against the controlled SSH test profiles."""

import json
import sys
from pathlib import Path

profile, pqcscan_path, ssh_audit_path, pqc_path = sys.argv[1:]
expect_pqc = profile == "pqc"
expected = "mlkem768x25519-sha256"
classical = "curve25519-sha256"


def load(path):
    with Path(path).open(encoding="utf-8") as stream:
        return json.load(stream)


# pqcscan: SSH KEX advertisement only.
scan = load(pqcscan_path)
ssh_result = scan["results"][0]["Ssh"]
assert ssh_result["error"] is None, ssh_result
pqc_algorithms = ssh_result["pqc_algos"] or []
nonpqc_algorithms = ssh_result["nonpqc_algos"] or []
assert (expected in pqc_algorithms) is expect_pqc, pqc_algorithms
assert classical in nonpqc_algorithms, nonpqc_algorithms
print(f"pqcscan {scan['version']}: advertised KEX classification matches {profile} profile")

# ssh-audit: advertised KEX list and host-key fingerprint inventory.
audit = load(ssh_audit_path)
audit_kex = [entry["algorithm"] for entry in audit["kex"]]
audit_keys = [entry["algorithm"] for entry in audit["key"]]
assert (expected in audit_kex) is expect_pqc, audit_kex
assert classical in audit_kex, audit_kex
assert "ssh-ed25519" in audit_keys, audit_keys
assert any(fp["hostkey"] == "ssh-ed25519" for fp in audit["fingerprints"]), audit.get(
    "fingerprints"
)
print(f"ssh-audit: advertised KEX and Ed25519 host-key fingerprint match {profile} profile")

# pqc: independently record KEXINIT offers and verify a host-key signature.
result = load(pqc_path)
observations = result["data"]["observations"]
offers = [
    item["facts"]["selected"]
    for item in observations
    if item["locator"] == "127.0.0.1:2222"
    and item["role"] == "SSH_KEX"
    and item["facts"].get("kind") == "OFFER"
    and item["facts"].get("row") == "ssh-kexinit"
]
assert (f"ssh-kex:{expected}" in offers) is expect_pqc, offers
assert f"ssh-kex:{classical}" in offers, offers
proved_keys = [
    item["facts"]
    for item in observations
    if item["locator"] == "127.0.0.1:2222"
    and item["role"] == "SSH_HOST_KEY"
    and item["facts"].get("kind") == "KEY"
    and item["facts"].get("binding") == "PROVED_POSSESSION"
]
assert proved_keys, "pqc did not record a host key with a verified handshake signature"
assert any(key["algorithm"] == "ssh-key:ssh-ed25519" for key in proved_keys), proved_keys
print(f"pqc: advertised KEX recorded and Ed25519 host-key signature verified for {profile} profile")
