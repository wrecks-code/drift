# A clean, minimal Ubuntu for tests/install/run.py: ubuntu-minimal with sudo, a user in `sudo` and
# systemd as in a real install. The packages Drift needs are only downloaded here (the slow part,
# kept in a layer); `drift setup` installs them in the run.
FROM ubuntu:26.04
ENV DEBIAN_FRONTEND=noninteractive
# docker-clean deletes every downloaded package; a real install does not have it.
# force-unsafe-io: a container is thrown away, so dpkg need not wait for the disk after every file.
RUN rm -f /etc/apt/apt.conf.d/docker-clean && echo force-unsafe-io > /etc/dpkg/dpkg.cfg.d/unsafe-io \
 && apt-get update && apt-get install -y ubuntu-minimal systemd-sysv dbus-user-session libpam-systemd sudo
RUN { userdel -r ubuntu 2>/dev/null || true; } && useradd -m -G sudo -s /bin/bash guest \
 && echo '%sudo ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/nopasswd \
 && mkdir -p /var/lib/systemd/linger && touch /var/lib/systemd/linger/guest
ARG PACKAGES
RUN apt-get install -y -d $PACKAGES
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
