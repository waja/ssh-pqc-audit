#!/bin/sh
set -eu

for command in docker ssh ssh-keygen; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "Required command not found: $command" >&2
        exit 1
    fi
done

compose_file=".ci/ssh/compose.yaml"
tmp_dir="$(mktemp -d)"
export SSH_TEST_PORT="${SSH_TEST_PORT:-2222}"
export SSH_TEST_AUTHORIZED_KEYS="$tmp_dir/authorized_keys"

cleanup() {
    status=$?
    if [ "$status" -ne 0 ]; then
        docker compose -f "$compose_file" logs --no-color || true
    fi
    docker compose -f "$compose_file" down --volumes --remove-orphans || true
    rm -rf "$tmp_dir"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

ssh-keygen -q -t ed25519 -N "" -C ssh-pqc-audit-ci -f "$tmp_dir/id_ed25519"
cp "$tmp_dir/id_ed25519.pub" "$SSH_TEST_AUTHORIZED_KEYS"

run_server() {
    config="$1"
    export SSH_TEST_SSHD_CONFIG="$config"
    docker compose -f "$compose_file" up -d --build --wait --wait-timeout 90
    host_key="$(docker compose -f "$compose_file" exec -T sshd cat /etc/ssh/ssh_host_ed25519_key.pub)"
    printf '[127.0.0.1]:%s %s\n' "$SSH_TEST_PORT" "$host_key" > "$tmp_dir/known_hosts"
}

stop_server() {
    docker compose -f "$compose_file" down --volumes --remove-orphans
}

ssh_command() {
    kex="$1"
    ssh -F /dev/null \
        -i "$tmp_dir/id_ed25519" \
        -o IdentitiesOnly=yes \
        -o BatchMode=yes \
        -o PreferredAuthentications=publickey \
        -o PasswordAuthentication=no \
        -o KbdInteractiveAuthentication=no \
        -o StrictHostKeyChecking=yes \
        -o UserKnownHostsFile="$tmp_dir/known_hosts" \
        -o GlobalKnownHostsFile=/dev/null \
        -o ConnectTimeout=5 \
        -o "KexAlgorithms=$kex" \
        -p "$SSH_TEST_PORT" \
        ssh-test@127.0.0.1 \
        'printf ssh-test-ok'
}

if ! ssh -Q kex | grep -Fxq "mlkem768x25519-sha256"; then
    echo "The test runner's OpenSSH client does not support mlkem768x25519-sha256." >&2
    ssh -V >&2
    exit 1
fi

echo "Testing PQC-enabled server profile..."
run_server "./sshd_config"
output="$(ssh_command "mlkem768x25519-sha256")"
if [ "$output" != "ssh-test-ok" ]; then
    echo "Unexpected PQC test output: $output" >&2
    exit 1
fi
echo "PQC-enabled profile passed: ML-KEM hybrid KEX negotiated and command executed."
stop_server

echo "Testing classical-only server profile..."
run_server "./sshd_config-classical"

if ssh_command "mlkem768x25519-sha256" >"$tmp_dir/pqc-output" 2>"$tmp_dir/pqc-error"; then
    echo "The classical-only server unexpectedly accepted an ML-KEM-only client proposal." >&2
    exit 1
fi
echo "Classical-only profile correctly rejected an ML-KEM-only client proposal."

output="$(ssh_command "curve25519-sha256")"
if [ "$output" != "ssh-test-ok" ]; then
    echo "Unexpected classical test output: $output" >&2
    exit 1
fi
echo "Classical-only profile passed: classical KEX negotiated and command executed."

echo "SSH container profile tests passed."
