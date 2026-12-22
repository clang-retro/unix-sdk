#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build the tools that the IA-64 Linux tests need:
#
#   - GNU binutils (https://www.gnu.org/software/binutils/, GPL) for
#     ia64-unknown-linux-gnu. The IA-64 back end of clang writes assembly
#     only, so clang runs ia64-unknown-linux-gnu-as and -ld.
#   - Ski (https://github.com/trofi/ski, GPL), an IA-64 simulator. bski runs
#     static IA-64 Linux programs on a Linux host.
#
#   linux/tools/build-ia64-tools.sh OUT
#
#   WORK               build directory (default: ./build-ia64-tools)
#   BINUTILS_VERSION   default: 2.45
#   SKI_SHA            the Ski commit to build
#
# OUT/bin gets ia64-unknown-linux-gnu-as, -ld and the other binutils, and
# bski. The tools are for the tests only: they are not part of the SDK.
#
# Needs a C compiler, make, autoconf, automake, libtool, autoconf-archive,
# flex, bison, gperf, ncurses and libelf with their headers (Debian and Ubuntu:
# build-essential autoconf automake libtool autoconf-archive flex bison
# gperf libelf-dev libncurses-dev).
set -e
out=${1:?usage: build-ia64-tools.sh OUT}
WORK=${WORK:-$PWD/build-ia64-tools}
BINUTILS_VERSION=${BINUTILS_VERSION:-2.45}
BINUTILS_SHA256=c50c0e7f9cb188980e2cc97e4537626b1672441815587f1eab69d2a1bfbef5d2
SKI_SHA=${SKI_SHA:-dfc2902ea1423d9b32543a5daf8026213f2b37a1}
mkdir -p "$out" "$WORK"
out=$(cd "$out" && pwd) WORK=$(cd "$WORK" && pwd)
jobs=$(nproc 2>/dev/null || echo 2)

# binutils
tarball=binutils-$BINUTILS_VERSION.tar.xz
if [ ! -f "$WORK/$tarball" ]; then
  curl -sSfL --retry 5 -o "$WORK/$tarball" \
    "https://ftp.gnu.org/gnu/binutils/$tarball"
fi
if [ "$BINUTILS_VERSION" = 2.45 ]; then
  echo "$BINUTILS_SHA256  $WORK/$tarball" | sha256sum -c -
fi
rm -rf "$WORK/binutils-$BINUTILS_VERSION" "$WORK/binutils-build"
tar -xJf "$WORK/$tarball" -C "$WORK"
mkdir -p "$WORK/binutils-build"
(cd "$WORK/binutils-build" &&
  "$WORK/binutils-$BINUTILS_VERSION/configure" \
    --target=ia64-unknown-linux-gnu --prefix="$out" --disable-nls \
    --disable-werror --disable-gdb --disable-gprofng --disable-sim \
    >"$WORK/binutils.log" 2>&1 &&
  make -j"$jobs" >>"$WORK/binutils.log" 2>&1 &&
  make install >>"$WORK/binutils.log" 2>&1) ||
  { tail -20 "$WORK/binutils.log"; exit 1; }

# Ski
if [ ! -d "$WORK/ski/.git" ]; then
  git init -q "$WORK/ski"
  git -C "$WORK/ski" remote add origin https://github.com/trofi/ski
fi
git -C "$WORK/ski" fetch -q --depth 1 origin "$SKI_SHA"
git -C "$WORK/ski" checkout -q -f FETCH_HEAD
git -C "$WORK/ski" clean -q -fdx
# ski.patch makes bski act as the Linux kernel does in these places:
#   - A program starts with the kernel's default ar.fpsr: all
#     floating-point traps off, 64-bit precision. bski left it at 0 (all
#     traps on, 24-bit precision in status field 0).
#   - close() of a descriptor that is not open fails with EBADF.
#   - unlinkat() works (std::filesystem::remove_all uses it), and openat()
#     with a directory descriptor uses the descriptor of the host.
git -C "$WORK/ski" apply "$(cd "$(dirname "$0")" && pwd)/ski.patch"
(cd "$WORK/ski" && ./autogen.sh && ./configure --prefix="$out" &&
  make -j"$jobs" && make install) >"$WORK/ski.log" 2>&1 ||
  { tail -20 "$WORK/ski.log"; exit 1; }
echo "tools written to $out/bin"
