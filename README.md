# What

This is an OS image that loads Firefox and opens a specified page, 
configurable via `config.toml`. A workflow creates an updated
image weekly.

# Why

I needed a kiosk-style OS to view the 
[Frigate](https://github.com/blakeblackshear/frigate) web UI on a Dell Wyse 
3030 LT. As such, I needed a low memory footprint OS that will always
open a specified Firefox URL I can set from `config.toml`; and one 
that will automatically update without manual intervention.

I also needed WireGuard tools (`wg-quick`) installed and video codecs 
for Frigate support.

Given that the Dell Wyse 3030 LT only has ~4GB of eMMC flash,
I opted to use an external USB flash drive for the OS disk. SecureBoot
can remain enabled as Fedora images are signed; however, USB boot
must be set to `Enabled` in the UEFI settings, and the USB device
must be enabled in the boot order menu.

# Results

With this OS, I am able to view a 1440p CCTV stream in real-time 
with ~600MiB memory left over:
```
[admin@kiosk1 ~]$ free -h
               total        used        free      shared  buff/cache   available
Mem:           1.8Gi       1.2Gi       188Mi       299Mi       826Mi       604Mi
Swap:          1.8Gi          0B       1.8Gi
```

# Instructions

## Build

To build locally, clone this repository:

```bash
git clone https://github.com/henryreed/kiosk
cd kiosk
```

Build it:

```bash
sudo podman build -t ghcr.io/henryreed/kioskos .
```

## Prepare a boot USB

To prepare a boot USB flash drive, configure your image:
```bash
mkdir output
vim config.toml
```

Example `config.toml`:

```toml
[[customizations.user]]
name = "admin"
password = "VerySecure123"
key = "ssh- some key here"
groups = ["wheel"]


[[customizations.filesystem]]
mountpoint = "/"
minsize = "20 GiB"

[customizations.kernel]
append = "kiosk.url=https://google.com/ kiosk.tz=America/Los_Angeles"
```

Change the `kiosk.url` to your URL, add your SSH key, 
change the password, and set the proper timezone.

Package it:

```bash
sudo podman run --rm -it --privileged \
  --security-opt label=type:unconfined_t   \
  -v ./config.toml:/config.toml:ro \
  -v ./output:/output \
  -v /var/lib/containers/storage:/var/lib/containers/storage \
  quay.io/centos-bootc/bootc-image-builder:latest \
  --type raw \
  --rootfs ext4 ghcr.io/henryreed/kioskos:latest
```

Burn it to a USB boot drive:

```bash
sudo dd if=output/image/disk.raw of=/dev/sdX bs=4M oflag=direct conv=fsync status=progress
```

## Customization

If you do not need WireGuard support, nor proprietary video codecs, change the
first RUN line in `Containerfile` to:

```
RUN dnf -y install gdm gnome-kiosk gnome-kiosk-script-session firefox \
    mesa-dri-drivers zram-generator-defaults && dnf clean all && \
    rm -rf /run/dnf /run/tuned /var/cache/* /var/lib/dnf && \
    find /var/log -type f -delete
```
