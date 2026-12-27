# A clean Arch for tests/install/run.py: the `base` system with sudo, a user in `wheel` and systemd
# as in a real install. The packages Drift needs are only downloaded here (the slow part, kept in a
# layer); `drift setup` installs them in the run.
FROM archlinux:latest
# The image leaves out translations and locale sources; a real install has them.
RUN sed -i '/^NoExtract/d' /etc/pacman.conf && pacman -Syu --noconfirm --needed base sudo && pacman -S --noconfirm glibc pacman
RUN sed -i 's/^#fr_FR.UTF-8/fr_FR.UTF-8/' /etc/locale.gen && locale-gen && echo LANG=fr_FR.UTF-8 > /etc/locale.conf
RUN useradd -m -G wheel -s /bin/bash guest \
 && echo '%wheel ALL=(ALL:ALL) NOPASSWD: ALL' > /etc/sudoers.d/wheel \
 && mkdir -p /var/lib/systemd/linger && touch /var/lib/systemd/linger/guest
# dbus-broker needs a machine id (the image has none); resolved and homed need more rights than a container has.
RUN rm -f /etc/machine-id && systemd-machine-id-setup \
 && systemctl mask systemd-resolved systemd-resolved-varlink.socket systemd-resolved-monitor.socket systemd-homed systemd-networkd-wait-online
ARG PACKAGES
RUN pacman -Sw --noconfirm --needed $PACKAGES
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
