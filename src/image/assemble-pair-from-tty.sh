#!/usr/bin/env bash
# Reuse the verified, profile-independent boot_a image for a desktop rootfs.
set -Eeuo pipefail

[[ $# == 3 ]] || { echo 'Usage: assemble-pair-from-tty.sh TTY_PAIR DESKTOP_ROOTFS NEW_OUTPUT' >&2; exit 2; }
tty_pair=$(realpath -- "$1")
rootfs=$(realpath -- "$2")
output=$(realpath -m -- "$3")
[[ ! -e $output && ! -L $output ]] || { echo 'Output already exists' >&2; exit 1; }
[[ -d $tty_pair && -d $rootfs && ! -L $tty_pair && ! -L $rootfs ]] || exit 1
[[ $(cat "$tty_pair/PROFILE-ID") == tty ]] || exit 1
profile=$(cat "$rootfs/PROFILE-ID")
case $profile in kde|gnome|phosh|plasma-mobile) ;; *) exit 1;; esac
# The desktop rootfs carries the label it was composed for; the tty boot image
# it reuses must have been packed for the same one, or the pair would ship a
# kernel that mounts a partition its own fstab does not name.
[[ -s $rootfs/ROOT-LABEL ]] || { echo 'Rootfs has no root label receipt' >&2; exit 1; }
root_label=$(cat "$rootfs/ROOT-LABEL")
case $root_label in userdata|linux) ;; *) echo "Invalid root label: $root_label" >&2; exit 1;; esac
[[ $(jq -er .root_partition "$tty_pair/manifest.json") == "$root_label" ]] || {
    echo 'TTY boot image was packed for a different root label' >&2; exit 1; }
[[ $(cat "$tty_pair/BUILD-INPUTS.sha256") == "$(cat "$rootfs/BUILD-INPUTS.sha256")" ]] || exit 1
(cd "$tty_pair" && sha256sum -c --status SHA256SUMS)
(cd "$rootfs" && sha256sum -c --status SHA256SUMS)
[[ $(jq -er .profile "$tty_pair/manifest.json") == tty ]] || exit 1
[[ $(jq -er .sha256.boot "$tty_pair/manifest.json") == "$(sha256sum "$tty_pair/fedora_boot.img" | cut -d' ' -f1)" ]] || exit 1
mkdir -p "$output"
for name in fedora_boot.img Image boot.config Module.symvers boot-initramfs.cpio.gz \
            stock-header.json boot-header.json BUILD-PLATFORM NATIVE-O82-36 \
            NATIVE-O82-36-RATES NATIVE-O82-36-ALL-RATES; do
    cp --reflink=auto "$tty_pair/$name" "$output/$name"
done
cp --reflink=auto "$rootfs/$root_label.img" "$output/$root_label.img"
cp --reflink=auto "$rootfs/$root_label.raw.img" "$output/$root_label.raw.img"
cp "$rootfs/PROFILE-ID" "$rootfs/TOUCH-PANEL" "$rootfs/LOCAL-BLOBS.sha256" "$output/"
jq --arg profile "$profile" --arg panel "$(cat "$rootfs/TOUCH-PANEL")" \
   --arg label "$root_label" \
   --arg root "$(sha256sum "$output/$root_label.img" | cut -d' ' -f1)" \
   --argjson root_bytes "$(stat -c %s "$rootfs/$root_label.raw.img")" \
   '.profile=$profile | .experimental_desktop=($profile=="phosh" or $profile=="plasma-mobile") |
    .root_partition=$label |
    .touch_panel=$panel | .root_image_logical_bytes=$root_bytes |
    .images=["fedora_boot.img", ($label + ".img")] |
    .sha256.root=$root | .sha256.userdata=(if $label=="userdata" then $root else null end)' \
   "$tty_pair/manifest.json" > "$output/manifest.json"
(cd "$output" && sha256sum fedora_boot.img "$root_label.img" Image boot.config Module.symvers \
    boot-initramfs.cpio.gz stock-header.json boot-header.json manifest.json PROFILE-ID \
    TOUCH-PANEL LOCAL-BLOBS.sha256 BUILD-PLATFORM NATIVE-O82-36 \
    NATIVE-O82-36-RATES NATIVE-O82-36-ALL-RATES > SHA256SUMS)
printf 'Image pair: %s/fedora_boot.img and %s/%s.img\n' "$output" "$output" "$root_label"
