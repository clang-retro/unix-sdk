#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Download the installer of a BSD system for tools/bsd-vm.py, and print
# the MEDIA argument of bsd-vm.py. The BSDs are free software, so anybody
# can get and pass on these files.
#
#   bsd/tools/fetch-bsd-media.sh SYSTEM DIR
#
# SYSTEM is a system of bsd-vm.py (for example netbsd-mipsel). A file that
# is already in DIR is not downloaded again. Set NETBSD_MIRROR or
# FREEBSD_MIRROR to use other mirrors.
set -e
system=${1:?usage: fetch-bsd-media.sh SYSTEM DIR}
dir=${2:?usage: fetch-bsd-media.sh SYSTEM DIR}
NETBSD_MIRROR=${NETBSD_MIRROR:-https://archive.netbsd.org/pub/NetBSD-archive}
FREEBSD_MIRROR=${FREEBSD_MIRROR:-https://download.freebsd.org/releases}
mkdir -p "$dir"

# get FILE URL: download URL to DIR/FILE (and expand it if URL ends in .gz
# or .xz), unless DIR/FILE is there.
get() {
  [ -s "$dir/$1" ] && return 0
  case $2 in
  *.gz) curl -sfL --retry 3 "$2" | gzip -dc >"$dir/$1.part" ;;
  *.xz) curl -sfL --retry 3 "$2" | xz -dc >"$dir/$1.part" ;;
  *) curl -sfL --retry 3 -o "$dir/$1.part" "$2" ;;
  esac
  mv "$dir/$1.part" "$dir/$1"
}

nb=$NETBSD_MIRROR/NetBSD-10.1
case $system in
netbsd-x86_64)
  get nb101-amd64-boot-com.iso "$nb/amd64/installation/cdrom/boot-com.iso"
  echo "$dir/nb101-amd64-boot-com.iso" ;;
netbsd-mipsel)
  get nb101-malta-el "$nb/evbmips-mipsel/installation/netbsd-INSTALL_MALTA.gz"
  echo "$dir/nb101-malta-el" ;;
netbsd-m68k)
  # virt68k, the port for QEMU's virt machine, starts with NetBSD 11.
  nb11=$NETBSD_MIRROR/NetBSD-11.0/virt68k
  get nb110-virt68k-GENERIC "$nb11/binary/kernel/netbsd-GENERIC.gz"
  get nb110-virt68k-ramdisk.fs "$nb11/installation/ramdisks/inst-ramdisk.fs"
  echo "$dir/nb110-virt68k-GENERIC,$dir/nb110-virt68k-ramdisk.fs" ;;
freebsd-x86_64)
  get fb144-amd64-bootonly.iso \
    "$FREEBSD_MIRROR/ISO-IMAGES/14.4/FreeBSD-14.4-RELEASE-amd64-bootonly.iso.xz"
  echo "$dir/fb144-amd64-bootonly.iso" ;;
*)
  echo "fetch-bsd-media.sh: no installer known for $system" >&2
  exit 1 ;;
esac
