FROM ubuntu:22.04@sha256:b682e31336cc8e0a73ed91ab32b7a95e32591c5ff09994490a20accf9b3600f9

RUN apt-get -o Acquire::Retries=3 update \
    && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
       acl cron iproute2 openssh-server procps sudo supervisor ufw util-linux \
    && rm -rf /var/lib/apt/lists/* /etc/ssh/ssh_host_*key*

WORKDIR /usr/local/share/codyssey
COPY container/ container/
COPY monitor.sh .
COPY vendor/ vendor/
RUN sha256sum -c vendor/SHA256SUMS && bash container/install.sh

ENTRYPOINT ["/bin/bash", "/usr/local/share/codyssey/container/start.sh"]
