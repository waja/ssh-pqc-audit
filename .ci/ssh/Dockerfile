FROM alpine:3.25

COPY entrypoint.sh /usr/local/bin/ssh-test-entrypoint

RUN chmod 0755 /usr/local/bin/ssh-test-entrypoint

ENTRYPOINT ["/usr/local/bin/ssh-test-entrypoint"]
