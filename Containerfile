FROM quay.io/fedora/fedora-bootc:latest

RUN dnf -y install https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm && \
    dnf -y swap ffmpeg-free ffmpeg --allowerasing && \
    dnf -y install libva-intel-driver libva-utils && \
    dnf -y install wireguard-tools && \
    dnf -y install gdm gnome-kiosk gnome-kiosk-script-session firefox \
    mesa-dri-drivers zram-generator-defaults && dnf clean all && \ 
    rm -rf /run/dnf /run/tuned /var/cache/* /var/lib/dnf && \ 
    find /var/log -type f -delete

COPY --chmod=0755 <<'EOF' /usr/libexec/kiosk-browser
#!/bin/sh
set -f   # don't treat ? or * in the URL as wildcards
URL=
for arg in $(cat /proc/cmdline); do
    case $arg in
        kiosk.url=*) URL=${arg#kiosk.url=} ;;
    esac
done
if [ -n "$URL" ]; then
    until curl -s -o /dev/null "$URL"; do sleep 2; done
fi
firefox --kiosk --private-window "${URL:-about:blank}"
sleep 2
exec "$0" "$@"
EOF

# Kiosk user and home directory
COPY <<'EOF' /usr/lib/sysusers.d/kiosk.conf
u kiosk 1001 "Kiosk" /var/home/kiosk /bin/bash
EOF

COPY <<'EOF' /usr/lib/tmpfiles.d/kiosk.conf
d /var/home/kiosk 0700 kiosk kiosk -
d /var/home/kiosk/.local 0700 kiosk kiosk -
d /var/home/kiosk/.local/bin 0700 kiosk kiosk -
L+ /var/home/kiosk/.local/bin/gnome-kiosk-script - - - - /usr/libexec/kiosk-browser
d /var/lib/AccountsService/users 0700 root root -
C /var/lib/AccountsService/users/kiosk 0600 root root - /usr/share/factory/kiosk-account
EOF

# Autologin into the kiosk session
COPY <<'EOF' /usr/share/factory/kiosk-account
[User]
Session=gnome-kiosk-script-wayland
SystemAccount=false
EOF

COPY <<'EOF' /etc/gdm/custom.conf
[daemon]
AutomaticLoginEnable=True
AutomaticLogin=kiosk
EOF

# No screen blanking
COPY <<'EOF' /etc/dconf/profile/user
user-db:user
system-db:local
EOF

COPY <<'EOF' /etc/dconf/db/local.d/00-kiosk
[org/gnome/desktop/session]
idle-delay=uint32 0
[org/gnome/settings-daemon/plugins/power]
sleep-inactive-ac-type='nothing'
EOF

# Fewer flash writes; update at 3am
COPY <<'EOF' /etc/systemd/journald.conf.d/volatile.conf
[Journal]
Storage=volatile
EOF

COPY <<'EOF' /etc/systemd/system/bootc-fetch-apply-updates.timer.d/night.conf
[Timer]
OnBootSec=
OnUnitInactiveSec=
OnCalendar=*-*-* 03:00
EOF

# Key only SSH auth
COPY <<'EOF' /etc/ssh/sshd_config.d/00-keys-only.conf
PasswordAuthentication no
KbdInteractiveAuthentication no
AuthenticationMethods publickey
PermitRootLogin no
EOF

# Set timezone via kernel argument (ugly but works)
COPY --chmod=0755 <<'EOF' /usr/libexec/kiosk-timezone
#!/bin/sh
for arg in $(cat /proc/cmdline); do
    case $arg in
        kiosk.tz=*) timedatectl set-timezone "${arg#kiosk.tz=}" ;;
    esac
done
EOF

COPY <<'EOF' /usr/lib/systemd/system/kiosk-timezone.service
[Unit]
Description=Set the time zone from the kernel command line

[Service]
Type=oneshot
ExecStart=/usr/libexec/kiosk-timezone

[Install]
WantedBy=multi-user.target
EOF

# Resolves linter warnings
COPY <<'EOF' /usr/lib/tmpfiles.d/kiosk-var.conf
d /var/lib/AccountsService 0775 root root -
d /var/lib/AccountsService/icons 0775 root root -
d /var/lib/bluetooth 0700 root root -
d /var/lib/bluetooth/mesh 0755 root root -
d /var/lib/color 0755 root root -
d /var/lib/color/icc 0755 root root -
d /var/lib/geoclue 0755 geoclue geoclue -
d /var/lib/tuned 0755 root root -
d /var/log/speech-dispatcher 0700 root root -
d /var/log/tuned 0755 root root -
EOF

RUN systemctl enable kiosk-timezone.service

# Fail the build if the session name has changed
RUN test -f /usr/share/wayland-sessions/gnome-kiosk-script-wayland.desktop
RUN dconf update && systemctl set-default graphical.target \
    && systemctl --global mask org.gnome.SettingsDaemon.MediaKeys.service \
    && systemctl enable gdm bootc-fetch-apply-updates.timer \
    && systemctl mask sleep.target suspend.target \
    && bootc container lint --no-truncate --fatal-warnings
