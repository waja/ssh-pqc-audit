FROM alpine:3.25

COPY entrypoint.sh /usr/local/bin/entrypoint.sh

RUN chmod 0755 /usr/local/bin/entrypoint.sh \
    && mkdir -p /etc/ssh/sshd_config.d

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
