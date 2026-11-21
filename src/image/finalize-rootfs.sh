#!/usr/bin/env bash
# Run after native systemd-hwdb has populated the composed Fedora installroot.
set -Eeuo pipefail
root=/workspace/root
[[ -d $root && -s $root/etc/udev/hwdb.bin ]] || { echo 'Missing composed root or hwdb' >&2; exit 1; }
phase_start=$SECONDS
phase_done() {
    printf '%s\t%s\n' "$1" "$((SECONDS - phase_start))" >> /workspace/timing.tsv
    phase_start=$SECONDS
}
hwdb_bytes=$(stat -c %s "$root/etc/udev/hwdb.bin")
((hwdb_bytes > 10000000)) || { echo "Incomplete hwdb.bin ($hwdb_bytes bytes)" >&2; exit 1; }
root_mib=$(cat /workspace/ROOT-MIB)
root_label=$(cat /workspace/ROOT-LABEL)
case $root_label in userdata|linux) ;; *) echo "Unknown root label: $root_label" >&2; exit 1 ;; esac
chmod 0755 "$root"
for name in tm/normal.bin tm/config.ini csot/normal.bin csot/config.ini reference.bin; do
    [[ -f $root/var/lib/uke-touch/$name && ! -L $root/var/lib/uke-touch/$name ]] || {
        echo "Missing private touch input: $name" >&2; exit 1;
    }
done
sha256sum "$root/var/lib/uke-touch/tm/normal.bin" \
    "$root/var/lib/uke-touch/tm/config.ini" \
    "$root/var/lib/uke-touch/csot/normal.bin" \
    "$root/var/lib/uke-touch/csot/config.ini" \
    "$root/var/lib/uke-touch/reference.bin" | \
    sed "s|  $root/var/lib/uke-touch/|  |" > /workspace/TOUCH-INSTALLED.sha256
truncate -s "$((root_mib * 1024 * 1024))" "/workspace/$root_label.raw.img"
mkfs.ext4 -q -F -b 4096 -L UKE_LINUX -m 0 \
    -E lazy_itable_init=0,lazy_journal_init=0 -d "$root" "/workspace/$root_label.raw.img"
phase_done ext4-population
e2fsck -fn "/workspace/$root_label.raw.img" >/workspace/ext4-check.txt
phase_done fsck
g++ -std=c++20 -O2 -Wall -Wextra -Werror /builder/android-sparse.cpp -o /workspace/android-sparse
/workspace/android-sparse encode "/workspace/$root_label.raw.img" "/workspace/$root_label.img"
/workspace/android-sparse decode "/workspace/$root_label.img" "/workspace/$root_label.readback.img"
cmp "/workspace/$root_label.raw.img" "/workspace/$root_label.readback.img"
phase_done sparse-roundtrip
rm "/workspace/$root_label.readback.img" /workspace/android-sparse
(cd "$root"; tar --numeric-owner --xattrs --acls -cpf - .) | zstd -T2 -3 -o /workspace/rootfs.tar.zst
phase_done rootfs-archive
sha256sum /workspace/rootfs.tar.zst "/workspace/$root_label.raw.img" \
    "/workspace/$root_label.img" /workspace/packages.tsv /workspace/PROFILE \
    /workspace/PROFILE-ID /workspace/ROOT-MIB /workspace/ROOT-LABEL \
    /workspace/KERNEL-RPMS.sha256 /workspace/CORE-RPM.sha256 \
    /workspace/HARDWARE-RPMS.sha256 /workspace/LOCAL-BLOBS.sha256 \
    /workspace/TOUCH-PANEL /workspace/TOUCH-INSTALLED.sha256 \
    /workspace/timing.tsv | \
    sed 's|/workspace/||' > /workspace/SHA256SUMS
