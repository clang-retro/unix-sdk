#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Download OpenBSD/i386 install CDs (cdXY.iso), for
# tests/run-openbsd-vm.sh. OpenBSD is free software, so anybody can get
# and pass on these images.
#
#   bsd/tools/fetch-openbsd-cd.sh DIR RELEASE...
#
# For example: fetch-openbsd-cd.sh cds 3.4 5.5 8.0 writes cds/cd34.iso,
# cds/cd55.iso and cds/cd80.iso, and prints their paths. A file that is
# already in DIR is not downloaded again. The OpenBSD CDN keeps only the
# newest releases, so the script also tries mirrors that keep all of
# them; set MIRRORS to use others.
set -e
dir=${1:?usage: fetch-openbsd-cd.sh DIR RELEASE...}
shift
MIRRORS=${MIRRORS:-"https://cdn.openbsd.org/pub/OpenBSD
https://mirror.math.princeton.edu/pub/OpenBSD
http://ftp.lysator.liu.se/pub/OpenBSD"}
mkdir -p "$dir"
for rel in "$@"; do
  iso=cd$(echo "$rel" | tr -d .).iso
  if [ ! -s "$dir/$iso" ]; then
    got=
    for m in $MIRRORS; do
      if curl -sfL --retry 3 -o "$dir/$iso.part" "$m/$rel/i386/$iso"; then
        mv "$dir/$iso.part" "$dir/$iso"
        got=1
        break
      fi
    done
    rm -f "$dir/$iso.part"
    [ -n "$got" ] || { echo "cannot download $iso" >&2; exit 1; }
  fi
  echo "$dir/$iso"
done
