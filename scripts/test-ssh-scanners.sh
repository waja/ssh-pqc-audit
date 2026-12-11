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
    pqcscan ssh-scan -t "127.0.0.1:$SSH_TEST_PORT" -o "$tmp_dir/pqcscan-$profile.json"

    echo "Running ssh-audit against $profile profile..."
    set +e
    ssh-audit -jj --skip-rate-test "127.0.0.1:$SSH_TEST_PORT" >"$tmp_dir/ssh-audit-$profile.json" 2>"$tmp_dir/ssh-audit-$profile.log"
    audit_status=$?
    set -e
    case "$audit_status" in
        0|2|3) ;;
        *)
            echo "ssh-audit failed to complete its probe (exit $audit_status):" >&2
            cat "$tmp_dir/ssh-audit-$profile.log" >&2
            exit 1
            ;;
    esac

    echo "Running pqc against $profile profile..."
    set +e
    pqc --db "$tmp_dir/pqc-$profile.db" "127.0.0.1:$SSH_TEST_PORT" --json >"$tmp_dir/pqc-$profile.json" 2>"$tmp_dir/pqc-$profile.log"
    pqc_status=$?
    set -e
    case "$pqc_status" in
        0|3|4) ;;
        *)
            echo "pqc failed to complete its probe (exit $pqc_status):" >&2
            cat "$tmp_dir/pqc-$profile.log" >&2
            exit 1
            ;;
    esac
    snapshot_id="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1], encoding="utf-8"))["meta"]["snapshot_id"])' "$tmp_dir/pqc-$profile.json")"
    pqc --db "$tmp_dir/pqc-$profile.db" show snapshot "$snapshot_id" >"$tmp_dir/pqc-snapshot-$profile.json"

    python3 scripts/assert-ssh-scanner-results.py "$profile" \
        "$tmp_dir/pqcscan-$profile.json" \
        "$tmp_dir/ssh-audit-$profile.json" \
        "$tmp_dir/pqc-snapshot-$profile.json"

    docker compose -f "$compose_file" down --volumes --remove-orphans
}

run_profile pqc
run_profile classical

echo "All SSH scanner interoperability checks passed."
