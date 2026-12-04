#!/bin/sh
set -eu

mount_dir=/srv/taskflow-data
disk=$(readlink -e /dev/disk/azure/scsi1/lun0)
test -b "$disk"
test "$(lsblk -dn -o TYPE "$disk")" = disk
test "$(lsblk -bdn -o SIZE "$disk")" = 34359738368
test "$(lsblk -nr -o TYPE "$disk")" = disk
root_source=$(findmnt -nro SOURCE /)
test "$(lsblk -dn -o PKNAME "$root_source")" != "$(basename "$disk")"
test "$root_source" != "$disk"
if findmnt --mountpoint "$mount_dir" >/dev/null; then
    test "$(findmnt -nro SOURCE --mountpoint "$mount_dir")" = "$disk"
else
    test -z "$(lsblk -nr -o MOUNTPOINTS "$disk")"
    signatures=$(wipefs --noheadings --output TYPE "$disk")
    case "$signatures" in
        '') mkfs.ext4 -L taskflow-data "$disk" ;;
        ext4) test "$(blkid -s LABEL -o value "$disk")" = taskflow-data ;;
        *) echo 'Unexpected disk signature. Stopping.' >&2; exit 1 ;;
    esac
fi

uuid=$(blkid -s UUID -o value "$disk")
test -n "$uuid"
install -d -m 0755 "$mount_dir"
entry="UUID=$uuid $mount_dir ext4 defaults,nofail,x-systemd.device-timeout=30s 0 2"
existing=$(findmnt --fstab -nr -o SOURCE --mountpoint "$mount_dir" || :)
if [ -z "$existing" ]; then
    printf '%s\n' "$entry" >> /etc/fstab
else
    test "$existing" = "UUID=$uuid"
fi
systemctl daemon-reload
mountpoint -q "$mount_dir" || mount "$mount_dir"
test "$(findmnt -nr -o UUID --mountpoint "$mount_dir")" = "$uuid"
umask 077
printf '%s\n' "$uuid" > /etc/taskflow-azure-disk-uuid
if [ ! -d "$mount_dir/postgres" ]; then
    install -d -m 0700 "$mount_dir/postgres"
fi
findmnt -n -o TARGET,FSTYPE --mountpoint "$mount_dir"
