#!/bin/sh
set -eu

for command in docker ssh-keygen pqcscan ssh-audit pqc python3; do
    if ! command -v "$command" >/dev/null 2>&1; then
        echo "Required command not found: $command" >&2
        exit 1
    fi
done

compose_file=".ci/ssh/compose.yaml"
tmp_dir="$(mktemp -d)"
evidence_dir="${SSH_TEST_EVIDENCE_DIR:-$(mktemp -d)}"
mkdir -p "$evidence_dir"
export SSH_TEST_PORT="${SSH_TEST_PORT:-2222}"
export SSH_TEST_AUTHORIZED_KEYS="$tmp_dir/authorized_keys"

ssh_audit_executable="$(command -v ssh-audit)"
ssh_audit_shebang="$(head -n 1 "$ssh_audit_executable")"
case "$ssh_audit_shebang" in
    '#!'*) ssh_audit_interpreter="${ssh_audit_shebang#\#!}" ;;
    *) echo "Unable to determine ssh-audit interpreter from $ssh_audit_executable" >&2; exit 1 ;;
esac
case "$ssh_audit_interpreter" in
    /usr/bin/env\ *)
        ssh_audit_interpreter="$(command -v "${ssh_audit_interpreter##* }")" || {
            echo "Unable to resolve ssh-audit interpreter: $ssh_audit_shebang" >&2
            exit 1
        }
        ;;
esac
ssh_audit_version="$("$ssh_audit_interpreter" -c 'from importlib.metadata import version; print(version("ssh-audit"))')" || {
    echo "Unable to determine ssh-audit version using $ssh_audit_interpreter" >&2
    exit 1
}

{
    echo "pqcscan: $(pqcscan --version 2>&1)"
    echo "pqc: $(pqc --version 2>&1)"
    echo "ssh-audit: $ssh_audit_version"
    echo "python: $(python3 --version 2>&1)"
    echo "endpoint: 127.0.0.1:$SSH_TEST_PORT"
} >"$evidence_dir/tool-versions.txt"

echo "Scanner evidence will be retained in: $evidence_dir"

cleanup() {
    status=$?
    if [ "$status" -ne 0 ]; then
        docker compose -f "$compose_file" logs --no-color >"$evidence_dir/docker-compose-failure.log" 2>&1 || true
        echo "Scanner test failed; evidence retained in $evidence_dir" >&2
    fi
    docker compose -f "$compose_file" down --volumes --remove-orphans || true
    rm -rf "$tmp_dir"
    exit "$status"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

ssh-keygen -q -t ed25519 -N "" -C ssh-pqc-audit-scanners -f "$tmp_dir/id_ed25519"
cp "$tmp_dir/id_ed25519.pub" "$SSH_TEST_AUTHORIZED_KEYS"

run_profile() {
    profile="$1"
    case "$profile" in
        pqc) config="./sshd_config-pqc.conf" ;;
        classical) config="./sshd_config-classical.conf" ;;
        *) echo "Unknown profile: $profile" >&2; exit 2 ;;
    esac

    export SSH_TEST_KEX_CONFIG="$config"
    echo "Starting controlled $profile SSH server..."
    docker compose -f "$compose_file" up -d --build --wait --wait-timeout 90

    echo "Running pqcscan against $profile profile..."
    pqcscan ssh-scan -t "127.0.0.1:$SSH_TEST_PORT" -o "$evidence_dir/pqcscan-$profile.json" \
        >"$evidence_dir/pqcscan-$profile.log" 2>&1

    echo "Running ssh-audit against $profile profile..."
    set +e
    ssh-audit -jj --skip-rate-test "127.0.0.1:$SSH_TEST_PORT" >"$evidence_dir/ssh-audit-$profile.json" 2>"$evidence_dir/ssh-audit-$profile.log"
    audit_status=$?
    set -e
    case "$audit_status" in
        0|2|3) ;;
        *)
            echo "ssh-audit failed to complete its probe (exit $audit_status):" >&2
            cat "$evidence_dir/ssh-audit-$profile.log" >&2
            exit 1
            ;;
    esac

    echo "Running pqc against $profile profile..."
    set +e
    pqc --db "$evidence_dir/pqc-$profile.db" "127.0.0.1:$SSH_TEST_PORT" --json >"$evidence_dir/pqc-$profile.json" 2>"$evidence_dir/pqc-$profile.log"
    pqc_status=$?
    set -e
    case "$pqc_status" in
        0|3|4) ;;
        *)
            echo "pqc failed to complete its probe (exit $pqc_status):" >&2
            cat "$evidence_dir/pqc-$profile.log" >&2
            exit 1
            ;;
    esac
    snapshot_id="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["meta"]["snapshot_id"])' "$evidence_dir/pqc-$profile.json")"
    pqc --db "$evidence_dir/pqc-$profile.db" show snapshot "$snapshot_id" >"$evidence_dir/pqc-snapshot-$profile.json"

    python3 scripts/assert-ssh-scanner-results.py "$profile" "127.0.0.1:$SSH_TEST_PORT" \
        "$evidence_dir/pqcscan-$profile.json" \
        "$evidence_dir/ssh-audit-$profile.json" \
        "$evidence_dir/pqc-snapshot-$profile.json"

    docker compose -f "$compose_file" down --volumes --remove-orphans
}

run_profile pqc
run_profile classical

echo "All SSH scanner interoperability checks passed."
echo "Scanner evidence retained in: $evidence_dir"
