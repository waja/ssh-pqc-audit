#!/bin/sh
set -eu

apk add --no-cache openssh-server

if ! sshd -V 2>&1 | grep -q 'OpenSSH_10\.6p2'; then
    echo "Expected OpenSSH 10.6p2 from Alpine 3.25." >&2
    sshd -V 2>&1 || true
    apk info -v openssh-server >&2 || true
    exit 1
fi

if ! id ssh-test >/dev/null 2>&1; then
    adduser -D -h /home/ssh-test -s /bin/sh ssh-test
fi

if [ ! -s /run/ssh-test/authorized_keys ]; then
    echo "Missing /run/ssh-test/authorized_keys (mount a test public key)." >&2
    exit 1
fi

install -d -m 0700 -o ssh-test -g ssh-test /home/ssh-test/.ssh
install -m 0600 -o ssh-test -g ssh-test \
    /run/ssh-test/authorized_keys /home/ssh-test/.ssh/authorized_keys

passwd -l ssh-test >/dev/null 2>&1 || true

ssh-keygen -A
mkdir -p /run/sshd

sshd -t -f /etc/ssh/sshd_config

effective_config="$(sshd -T -f /etc/ssh/sshd_config 2>&1)" || {
    echo "Unable to evaluate the effective sshd configuration:" >&2
    echo "$effective_config" >&2
    exit 1
}
effective_kex="$(printf '%s\\n' "$effective_config" | sed -n 's/^kexalgorithms //p')"
case "$effective_kex" in
    *mlkem768x25519-sha256*) ;;
    *)
        echo "The effective sshd configuration does not offer mlkem768x25519-sha256." >&2
        echo "Effective KEX algorithms: $effective_kex" >&2
        echo "$effective_config" >&2
        exit 1
        ;;
esac

exec /usr/sbin/sshd -D -e -f /etc/ssh/sshd_config
