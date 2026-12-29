#!/bin/sh
# Starts Studio in the folder this is in, unpacked from the image on another Linux machine, for the site it is reached by.
# As root: /machine/start.sh cube.example.com
set -eu
cd "$(dirname "$0")"
for part in proc sys dev; do mount --rbind "/$part" "$part"; done
echo "127.0.0.1 localhost" > etc/hosts
exec env -i HOME=/root PATH=/opt/swift/usr/bin:/usr/sbin:/usr/bin:/sbin:/bin STUDIO_HOST="$1" \
  chroot . /studio/.build/release/c2c view /play/cube 8787 --no-open
