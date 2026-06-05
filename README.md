# snd_hda_macbookpro-akmod

RPM package for the custom Cirrus Logic CS8409 HDA codec driver with Apple MacBook/iMac support. Builds the patched kernel module via rpmbuild and layers it on Bazzite/immutable Fedora via rpm-ostree.

## What this fixes

On Apple hardware with a CS8409 codec (2017 27" iMac, MacBook Pro with phantom audio issue), the stock Linux kernel driver shows the codec as "Generic" and only provides limited/no audio output. This driver adds Apple-specific initialization to enable:

- Internal 4-speaker output (tweeter + woofer per side)
- Headphone/headset jack detection
- Headset microphone (when connected)

## Tested hardware

- 2017 27" iMac (iMac18,2) on Bazzite 44, kernel `6.19.14-ogc5.1.fc44.x86_64`

## Prerequisites

- Bazzite, Fedora Silverblue/Kinoite, or similar immutable Fedora-based distro
- Build tools and kernel headers:
  ```bash
  rpm-ostree install gcc kernel-devel make patch rpm-build
  sudo systemctl reboot
  ```

## Build

```bash
# Set up rpmbuild directories
mkdir -p ~/rpmbuild/{SOURCES,SPECS}

# Copy spec and source tarball to rpmbuild dirs
cp snd_hda_macbookpro.spec ~/rpmbuild/SPECS/
cp snd_hda_macbookpro-0.1.0.tar.gz ~/rpmbuild/SOURCES/
sudo cp snd_hda_macbookpro-0.1.0.tar.gz /root/rpmbuild/SOURCES/

# Build (as root since rpmbuild needs kernel headers)
sudo rpmbuild -ba ~/rpmbuild/SPECS/snd_hda_macbookpro.spec
```

The RPM will be at `/root/rpmbuild/RPMS/x86_64/snd_hda_macbookpro-0.1.0-1.fc44.x86_64.rpm`.

## Install

```bash
# Layer the RPM into the next boot deployment
sudo rpm-ostree install /root/rpmbuild/RPMS/x86_64/snd_hda_macbookpro-0.1.0-1.fc44.x86_64.rpm

# Reboot to activate
sudo systemctl reboot
```

## Post-install Fixes

Bazzite masks PipeWire services and sockets by default, and `/dev/snd` devices require `audio` group membership. Run the included script as root to fix all existing users:

```bash
sudo bash fix-pipewire-all-users.sh
```

This script:
1. Adds all non-system users (UID >= 1000) to the `audio` group
2. Enables `loginctl linger` so user services start at boot
3. Unmasks PipeWire services and sockets for each user
4. Enables and starts PipeWire, PipeWire-Pulse, and WirePlumber

**All users must log out and back in** for group membership changes and PipeWire device discovery to take effect.

### Fixing a future user

When a new user account is created, run:

```bash
# Add to audio group
sudo usermod -aG audio newuser

# Enable linger
sudo loginctl enable-linger newuser

# Unmask and enable PipeWire (as root, targeting the user)
sudo -u newuser bash -c 'export XDG_RUNTIME_DIR=/run/user/$(id -u newuser); systemctl --user unmask pipewire pipewire-pulse wireplumber pipewire.socket pipewire-pulse.socket; systemctl --user enable --now pipewire pipewire-pulse wireplumber'
```

## Verify

```bash
# Check the module is loaded from /extra/ (not the stock location)
modinfo snd_hda_codec_cs8409 | grep filename
# Should show: /lib/modules/.../extra/snd_hda_macbookpro/snd-hda-codec-cs8409.ko

# Check audio devices are visible
aplay -l
# Should show: CS8409/CS42L83 Analog on card 0

# Check PulseAudio/PipeWire sinks
pactl list sinks short
# Should list an analog stereo sink (not just auto_null)

# Check kernel log for Apple driver init
sudo dmesg | grep cs8409
# Should show: "trying APPLE" and "line_outs=2"

# Verify audio group membership
id $USER
# Should show audio group
```

## How it works

1. **Build phase**: Downloads kernel source, extracts the `sound/hda` subtree, replaces Makefiles to narrow the build to just the Cirrus codec, applies Apple-specific patches from `patch_cirrus/`, and compiles the module.
2. **Install phase**: Places the custom `.ko` in `/lib/modules/<kernel>/extra/snd_hda_macbookpro/` and installs a modprobe config that intercepts loads of the stock `snd_hda_codec_cs8409` and loads our patched version instead.
3. **At boot**: The modprobe override ensures the custom driver is loaded before the stock one, replacing the Dell-only driver with Apple hardware support.

## Troubleshooting

### "Connection to sound system lost" in desktop

This means PipeWire cannot find real ALSA devices. Common causes:
- User not in `audio` group → `sudo usermod -aG audio $USER` and relogin
- PipeWire services masked → run `fix-pipewire-all-users.sh`
- PipeWire not restarted after group change → `systemctl --user restart pipewire wireplumber`

### `pactl list sinks short` shows only `auto_null`

PipeWire is running but hasn't discovered ALSA devices. Restart the services:

```bash
systemctl --user restart pipewire wireplumber pipewire-pulse
```

If still broken, log out and log back in (group membership changes require a full session restart).

### `aplay -l` shows no soundcards

The user lacks read access to `/dev/snd/*` devices. Check:

```bash
ls -la /dev/snd/        # should show root:audio ownership
id $USER                # should include audio group
```

### Modprobe override not working

Check that the config file is installed and non-empty:

```bash
cat /etc/modprobe.d/snd_hda_macbookpro.conf
```

## Uninstall

```bash
sudo rpm-ostree uninstall snd_hda_macbookpro
sudo systemctl reboot
```

## Rebuilding for a new kernel

When the kernel updates, rebuild the RPM on the new kernel:

```bash
# Update kernel-devel to match the new kernel
sudo rpm-ostree upgrade
sudo systemctl reboot

# Rebuild
sudo rpmbuild -ba ~/rpmbuild/SPECS/snd_hda_macbookpro.spec

# Replace the layered package
sudo rpm-ostree uninstall snd_hda_macbookpro
sudo rpm-ostree install /root/rpmbuild/RPMS/x86_64/snd_hda_macbookpro-*.rpm
sudo systemctl reboot
```

## Upstream

Source driver patches from [davidjo/snd_hda_macbookpro](https://github.com/davidjo/snd_hda_macbookpro).

## Credits
All this work was completed by Claude Code running Qwen 3.6:27B "supervised" by Dan Garfield. 