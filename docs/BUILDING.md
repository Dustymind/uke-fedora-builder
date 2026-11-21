# Build Fedora 44 images for Xiaomi Pad 7

Run these commands from the root of the `uke-fedora` workspace. Docker or
Podman, `avbtool`, `jq`, `g++`, `python3`, `sha256sum` and `zstd` must be available. The
stock boot template and required OS3.0.304.0 OEM files are bundled and
verified by the script.

For KDE and GNOME:

```sh
./uke-fedora-builder/build-images.sh --cross-kernel \
  --profiles kde,gnome --output build/images-desktop
```

Omit `--cross-kernel` on an ARM64 host. Without `--profiles`, the builder makes
separate TTY, KDE, GNOME, Phosh and Plasma Mobile pairs. Desktop builds also
produce a TTY pair as a shared prerequisite. The script creates files only;
it does not flash or select a slot.

Each rootfs contains both pinned TM and CSOT touch pairs. The daemon reads
GPIO26 and selects the matching pair before loading firmware. TM was tested on
the available tablet; CSOT still needs physical validation.

## Root partition

`--root-label` selects the GPT partition the images mount as `/`. The default
`userdata` is the single-partition layout: Fedora owns the whole Android data
partition. `linux` keeps that partition for Android and mounts a dedicated
`linux` partition instead, which is the layout the coexisting install uses.

One flag changes three things at once, and they have to agree:

| Where | `userdata` | `linux` |
| --- | --- | --- |
| `/etc/fstab` root line | `PARTLABEL=userdata` | `PARTLABEL=linux` |
| boot cmdline token | `senemos.root=userdata` | `senemos.root=linux` |
| root image in the pair | `userdata.img` | `linux.img` |

The rootfs records its choice in `ROOT-LABEL`; `build-boot-a.sh` refuses a
rootfs composed for a different label, and the audit fails when the fstab line,
the receipt and the image name disagree. The image filesystem label stays
`UKE_LINUX` either way, because the root guard only requires that label for a
`userdata` root.

Release archives and the CI workflow still look for `userdata.img`, so a
`--root-label linux` build is an install artifact. The umbrella repository's
`docs/INSTALL.md` describes the flashing sequence for both layouts.

Three scripts build three different things and share only the kernel build:

```sh
# kernel RPMs only - install on a running tablet, boot_a follows automatically
./uke-fedora-builder/build-rpms.sh --output build/rpms

# boot_a only - skips the rootfs entirely
./uke-fedora-builder/build-boot-images.sh --profiles kde --output build/boot

# the rootfs and both images
./uke-fedora-builder/build-images.sh --profiles kde --output build/images
```

See [build targets](BUILD-TARGETS.md) for what each one produces, what it
skips, and how the output reaches the tablet.

Check progress or stop a running build from another terminal:

```sh
./uke-fedora-builder/build-images.sh --status --output build/images-desktop
./uke-fedora-builder/build-images.sh --stop --output build/images-desktop
```

To continue an interrupted build, repeat the build command with `--resume`.
The detailed log is `build.log` in the output directory. Completed stages and
matching RPMs are reused after input and checksum checks. See
[Fedora 44 build cache](BUILD-CACHE.md) for cache details.
Run `--audit-only` with the original `--profiles` and `--output` to check
completed image pairs again without rebuilding them.
If a mirror advertises the missing Fedora 44 `ca-certificates` update, the
builder obtains that exact RPM from Fedora Koji and checks its pinned SHA-256.
The Koji build is unsigned; this fallback uses the pinned hash instead of an
RPM signature and is reported in the build log.

Before using an image, check that `status.json` says `complete` and read
`audit-report.txt` beside the images. The builder checks image hashes,
critical rootfs files and that no package scriptlet failed. It rebuilds the
udev hardware database with native Fedora 44 tools before making each root
image (`userdata.img` or `linux.img`); an incomplete database fails the audit.

The TTY profile includes an experimental touchscreen keyboard. Its service
starts only when the framebuffer, touchscreen and uinput devices are present.
Touch-only account setup on the Xiaomi Pad 7 still needs a physical test.
