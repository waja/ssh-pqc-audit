#!/bin/sh
set -eu

apk add --no-cache openssh-server

echo "Installed OpenSSH version:"
sshd -V 2>&1 || true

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

ssh-keygen -A
passwd -d ssh-test >/dev/null
mkdir -p /run/sshd

sshd -t -f /etc/ssh/sshd_config

exec /usr/sbin/sshd -D -e -f /etc/ssh/sshd_config
