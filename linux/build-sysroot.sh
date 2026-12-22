#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build the Linux sysroot for static programs: picolibc with its Linux layer
# and the compiler-rt builtins.
#
#   BIN=... LLVM_SRC=... PICOLIBC_SRC=... linux/build-sysroot.sh OUT
#
#   TARGET        the target triple. Only ia64-unknown-linux-gnu (Itanium)
#                 at this time, which is the default.
#   BIN           directory with clang, llvm-ar and the other LLVM tools
#                 (clang-retro/llvm, with the back end of the CPU)
#   LLVM_SRC      clang-retro/llvm checkout (compiler-rt)
#   PICOLIBC_SRC  clang-retro/picolibc checkout
#   WORK          build directory (default: ./build-$TARGET)
#   CXXLIB        no: do not build the C++ library (libc++, libc++abi and
#                 libunwind, with tools/build-libcxx.sh). It needs the
#                 runtimes, libcxx, libcxxabi and libunwind of LLVM_SRC.
#
# The IA-64 back end writes assembly only. The GNU binutils for the target
# (ia64-unknown-linux-gnu-as and -ld) must be on PATH.
# linux/tools/build-ia64-tools.sh builds them.
#
# OUT gets the layout that clang's Linux driver links against with -static
# (pass it with --sysroot):
#
#   usr/include/  picolibc's headers
#   usr/lib/      crt1.o (picolibc's start code), libc.a (with the Linux
#                 layer in it), libm.a, libgcc.a (compiler-rt's builtins),
#                 and empty crti.o, crtn.o, crtbegin.o, crtend.o and
#                 libgcc_eh.a, which the driver asks for.
#                 With the C++ library also libc++.a, libc++abi.a and
#                 libunwind.a, and usr/include/c++/v1/ has the libc++
#                 headers. C++ exceptions use the IA-64 unwind tables.
#
# Everything in it can be redistributed. Nothing from Linux or glibc is in
# it.
set -e
out=${1:?usage: build-sysroot.sh OUT}
: "${BIN:?set BIN}" "${LLVM_SRC:?set LLVM_SRC}" "${PICOLIBC_SRC:?set PICOLIBC_SRC}"
TARGET=${TARGET:-ia64-unknown-linux-gnu}
case $TARGET in
ia64-unknown-linux-gnu) backend=ia64 ;;
*) echo "no Linux sysroot for $TARGET (see the list at the top of $0)" >&2; exit 1 ;;
esac
WORK=${WORK:-$PWD/build-$TARGET}
mkdir -p "$out/usr/include" "$out/usr/lib" "$WORK"
out=$(cd "$out" && pwd) WORK=$(cd "$WORK" && pwd)
PATH=$BIN:$PATH
export PATH
triple=$TARGET

"$BIN/clang" --target=$triple -print-targets | grep -qw -- "$backend" ||
  { echo "$BIN/clang has no $backend back end" >&2; exit 1; }
command -v "$triple-as" >/dev/null ||
  { echo "$triple-as is not on PATH (see linux/tools/build-ia64-tools.sh)" >&2; exit 1; }

# picolibc, with its Linux layer. Long double is the 80-bit format, so
# printf and scanf take it. GNU ld's own linker script gives
# __init_array_start and __preinit_array_start but not picolibc's
# __bothinit_array_start, so -Dinitfini=true makes the start code use the
# two arrays (and _init, which the empty crti.o does not define).
pb=$WORK/picolibc pi=$WORK/picolibc-install
rm -rf "$pb" "$pi"
meson setup "$pb" "$PICOLIBC_SRC" \
  --cross-file "$PICOLIBC_SRC/scripts/cross-clang-$triple.txt" \
  -Dos-linux=true -Dmultilib=false -Dsemihost=false -Dtests=false \
  -Dposix-console=true -Dsingle-thread=true -Dthread-local-storage=false -Dmb-capable=true \
  -Dio-long-double=true -Dinitfini=true -Dspecsdir=none \
  --prefix="$pi" >"$WORK/picolibc.log" 2>&1 ||
  { tail -20 "$WORK/picolibc.log"; exit 1; }
ninja -C "$pb" install >>"$WORK/picolibc.log" 2>&1 ||
  { grep -E 'error|FAILED' "$WORK/picolibc.log" | head -20; exit 1; }
cp -R "$pi/include/." "$out/usr/include/"
cp "$pi/lib/libm.a" "$out/usr/lib/"
cp "$pi/lib/crt0-linux.o" "$out/usr/lib/crt1.o"
# The driver links -lc only: put the Linux layer into libc.a, and after it
# the parts of the fallback layer that the Linux layer calls
# (such as __fallback_pathconf). The other fallback objects have Linux
# versions, and stay out.
# (llvm-ar qL adds the members of an archive, also the ones with a name
# that starts with a dot, such as .._unix_unix-realpath.c.o.)
rm -rf "$WORK/fallback-objs"
mkdir -p "$WORK/fallback-objs"
(cd "$WORK/fallback-objs" && "$BIN/llvm-ar" x "$pi/lib/libos-fallback.a")
cp "$pi/lib/libc.a" "$out/usr/lib/libc.a"
"$BIN/llvm-ar" qL "$out/usr/lib/libc.a" "$pi/lib/liblinux.a"
need=$("$BIN/llvm-nm" -u "$pi/lib/liblinux.a" | awk '$2 ~ /^__fallback_/ { print $2 }' | sort -u)
for o in "$WORK"/fallback-objs/*; do
  for f in $need; do
    if "$BIN/llvm-nm" --defined-only "$o" | grep -qw "$f"; then
      "$BIN/llvm-ar" q "$out/usr/lib/libc.a" "$o"
      break
    fi
  done
done
"$BIN/llvm-ranlib" "$out/usr/lib/libc.a"

# compiler-rt builtins: 64-bit division, floating-point division and the
# like. They are built with the sysroot, so the driver finds picolibc's
# headers, not the host's.
bb=$WORK/builtins
rm -rf "$bb"
cmake -G Ninja -S "$LLVM_SRC/compiler-rt/lib/builtins" -B "$bb" \
  -DCMAKE_SYSTEM_NAME=Generic -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER="$BIN/clang" -DCMAKE_ASM_COMPILER="$BIN/clang" \
  -DCMAKE_CXX_COMPILER="$BIN/clang++" \
  -DCMAKE_C_COMPILER_TARGET=$triple \
  -DCMAKE_CXX_COMPILER_TARGET=$triple \
  -DCMAKE_ASM_COMPILER_TARGET=$triple \
  -DCMAKE_C_FLAGS="--sysroot=$out" -DCMAKE_CXX_FLAGS="--sysroot=$out" \
  -DCMAKE_ASM_FLAGS="--sysroot=$out" \
  -DCMAKE_AR="$BIN/llvm-ar" -DCMAKE_RANLIB="$BIN/llvm-ranlib" \
  -DCMAKE_NM="$BIN/llvm-nm" \
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
  -DCOMPILER_RT_DEFAULT_TARGET_ONLY=ON -DCOMPILER_RT_BAREMETAL_BUILD=ON \
  -DCOMPILER_RT_OS_DIR=linux -DLLVM_CMAKE_DIR="$BIN/../lib/cmake/llvm" \
  >"$WORK/builtins.log" 2>&1 ||
  { tail -20 "$WORK/builtins.log"; exit 1; }
ninja -C "$bb" >>"$WORK/builtins.log" 2>&1 ||
  { grep -E 'error|FAILED' "$WORK/builtins.log" | head -20; exit 1; }
cp "$bb"/lib/linux/libclang_rt.builtins-*.a "$out/usr/lib/libgcc.a"
rm -f "$out/usr/lib/libgcc_eh.a"
"$BIN/llvm-ar" rc "$out/usr/lib/libgcc_eh.a"

# What else the driver links: the C++ runtime's start and end files, which
# a static C program doesn't need. picolibc's start code runs the
# constructors itself.
for f in crti crtn crtbegin crtend; do
  : | "$BIN/clang" --target=$triple -x c -c - -o "$out/usr/lib/$f.o"
done

# The C++ library, with the thread support: picolibc's Linux layer has the
# user-mode POSIX threads of its UNIX layers on IA-64.
if [ "${CXXLIB:-yes}" != no ]; then
  BIN=$BIN LLVM_SRC=$LLVM_SRC TARGET=$triple WORK=$WORK/libcxx \
    sh "$(dirname "$0")/../tools/build-libcxx.sh" "$out"
fi
echo "sysroot written to $out"
