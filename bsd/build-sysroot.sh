#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build the FreeBSD, NetBSD or OpenBSD sysroot for static programs: picolibc
# with its BSD layer and the compiler-rt builtins.
#
#   BIN=... LLVM_SRC=... PICOLIBC_SRC=... bsd/build-sysroot.sh OUT
#
#   TARGET        the target triple, <cpu>-unknown-<bsd>. The CPUs:
#                   FreeBSD  i386, x86_64, powerpc
#                   NetBSD   i386, x86_64, m68k, powerpc, sparc, mips, mipsel
#                   OpenBSD  i386, x86_64, powerpc, sparc
#                 Default: i386-unknown-$BSD.
#   BSD           freebsd (default), netbsd or openbsd, if TARGET is not set
#   BIN           directory with clang, llvm-ar and the other LLVM tools
#                 (clang-retro/llvm, with the back end of the CPU)
#   LLVM_SRC      clang-retro/llvm checkout (compiler-rt)
#   PICOLIBC_SRC  clang-retro/picolibc checkout
#   WORK          build directory (default: ./build-$TARGET)
#   CXXLIB        no: do not build the C++ library (libc++, libc++abi and
#                 libunwind, with tools/build-libcxx.sh). It needs the
#                 runtimes, libcxx, libcxxabi and libunwind of LLVM_SRC.
#
# OUT gets the layout clang's FreeBSD, NetBSD or OpenBSD driver links against (pass
# it with --sysroot):
#
#   usr/include/  picolibc's headers
#   usr/lib/      FreeBSD: crt1.o libc.a libm.a; libgcc.a, which is
#                 compiler-rt's builtins (as on FreeBSD itself), and empty
#                 crti.o, crtn.o, crtbeginT.o, crtend.o and libgcc_eh.a,
#                 which the driver asks for.
#                 NetBSD: crt0.o (the start code), libc.a with the builtins
#                 in it (as on NetBSD itself), libm.a, and empty crti.o,
#                 crtn.o, crtbegin.o and crtend.o. On m68k and MIPS, the
#                 driver also links libgcc.a (the builtins) and an empty
#                 libgcc_eh.a.
#                 OpenBSD: crt0.o and rcrt0.o (the start code, for
#                 -no-pie and for the default static PIE), libc.a, libm.a,
#                 libcompiler_rt.a (compiler-rt's builtins, as on OpenBSD
#                 itself) and empty crtbegin.o, crtend.o and libpthread.a.
#   usr/include/c++/v1/, usr/lib/libc++.a and the other C++ libraries:
#                 refer to tools/build-libcxx.sh.
#
# Everything in it can be redistributed. Nothing from the BSDs is used.
set -e
out=${1:?usage: build-sysroot.sh OUT}
: "${BIN:?set BIN}" "${LLVM_SRC:?set LLVM_SRC}" "${PICOLIBC_SRC:?set PICOLIBC_SRC}"
BSD=${BSD:-freebsd}
TARGET=${TARGET:-i386-unknown-$BSD}
cpu=${TARGET%%-*}
BSD=${TARGET##*-}
# The flags of the library and the builtins, and the LLVM back end.
rtflags=
case $TARGET in
i386-unknown-freebsd|i386-unknown-netbsd|i386-unknown-openbsd)
  flags=-march=i486 backend=x86 ;;
x86_64-unknown-freebsd|x86_64-unknown-netbsd|x86_64-unknown-openbsd)
  flags= backend=x86-64 ;;
powerpc-unknown-freebsd|powerpc-unknown-netbsd|powerpc-unknown-openbsd)
  flags= backend=ppc32 ;;
m68k-unknown-netbsd)
  # The large code model: the small one reaches only 32 KB of data.
  flags="-m68020 -mcmodel=large" backend=m68k
  # lld does not take the GOT relocations of m68k code built with -fPIC.
  rtflags=-DCOMPILER_RT_BUILTINS_ENABLE_PIC=OFF ;;
sparc-unknown-netbsd|sparc-unknown-openbsd)
  flags=-mcpu=v8 backend=sparc ;;
mips-unknown-netbsd|mipsel-unknown-netbsd)
  # clang crashes on some code for MIPS I with shrink wrapping.
  flags="-march=mips1 -mllvm -enable-shrink-wrap=false" backend=$cpu ;;
*) echo "no BSD sysroot for $TARGET (see the list at the top of $0)" >&2; exit 1 ;;
esac
WORK=${WORK:-$PWD/build-$TARGET}
mkdir -p "$out/usr/include" "$out/usr/lib" "$WORK"
out=$(cd "$out" && pwd) WORK=$(cd "$WORK" && pwd)
PATH=$BIN:$PATH
export PATH
triple=$TARGET

"$BIN/clang" --target=$triple -print-targets | grep -qw -- "$backend" ||
  { echo "$BIN/clang has no $backend back end" >&2; exit 1; }

# picolibc, with its malloc on top of the BSD layer's sbrk.
pb=$WORK/picolibc pi=$WORK/picolibc-install
rm -rf "$pb" "$pi"
meson setup "$pb" "$PICOLIBC_SRC" \
  --cross-file "$PICOLIBC_SRC/scripts/cross-clang-$triple.txt" \
  -Dos-bsd=true -Dmultilib=false -Dpicocrt=false \
  -Dsemihost=false -Dtests=false -Dposix-console=true -Dsingle-thread=true -Dmb-capable=true \
  -Dthread-local-storage=false -Dspecsdir=none \
  --prefix="$pi" >"$WORK/picolibc.log" 2>&1 ||
  { tail -20 "$WORK/picolibc.log"; exit 1; }
ninja -C "$pb" install >>"$WORK/picolibc.log" 2>&1 ||
  { grep -E 'error|FAILED' "$WORK/picolibc.log" | head -20; exit 1; }
cp -R "$pi/include/." "$out/usr/include/"
for f in libc.a libm.a; do
  cp "$pi/lib/$f" "$out/usr/lib/"
done
if [ "$BSD" = netbsd ]; then
  cp "$pi/lib/crt1.o" "$out/usr/lib/crt0.o"
elif [ "$BSD" = openbsd ]; then
  cp "$pi/lib/crt1.o" "$out/usr/lib/crt0.o"
  cp "$pi/lib/rcrt0.o" "$out/usr/lib/rcrt0.o"
else
  cp "$pi/lib/crt1.o" "$out/usr/lib/crt1.o"
fi

# compiler-rt builtins: 64-bit division and the like. They are built with
# the sysroot, so the driver finds picolibc's headers, not the host's.
bb=$WORK/builtins
rm -rf "$bb"
cmake -G Ninja -S "$LLVM_SRC/compiler-rt/lib/builtins" -B "$bb" \
  -DCMAKE_SYSTEM_NAME=Generic -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_C_COMPILER="$BIN/clang" -DCMAKE_ASM_COMPILER="$BIN/clang" \
  -DCMAKE_CXX_COMPILER="$BIN/clang++" \
  -DCMAKE_C_COMPILER_TARGET=$triple \
  -DCMAKE_CXX_COMPILER_TARGET=$triple \
  -DCMAKE_ASM_COMPILER_TARGET=$triple \
  -DCMAKE_C_FLAGS="$flags --sysroot=$out" -DCMAKE_ASM_FLAGS="$flags --sysroot=$out" \
  -DCMAKE_AR="$BIN/llvm-ar" -DCMAKE_RANLIB="$BIN/llvm-ranlib" \
  -DCMAKE_NM="$BIN/llvm-nm" \
  -DCMAKE_TRY_COMPILE_TARGET_TYPE=STATIC_LIBRARY \
  -DCOMPILER_RT_DEFAULT_TARGET_ONLY=ON -DCOMPILER_RT_BAREMETAL_BUILD=ON \
  -DCOMPILER_RT_OS_DIR=$BSD -DLLVM_CMAKE_DIR="$BIN/../lib/cmake/llvm" $rtflags \
  >"$WORK/builtins.log" 2>&1 ||
  { tail -20 "$WORK/builtins.log"; exit 1; }
ninja -C "$bb" >>"$WORK/builtins.log" 2>&1 ||
  { grep -E 'error|FAILED' "$WORK/builtins.log" | head -20; exit 1; }
lib=$(ls "$bb"/lib/$BSD/libclang_rt.builtins-*.a)
if [ "$cpu" = i386 ]; then
  # compiler-rt's x86 assembly for these conversions uses SSE2, which an
  # i486 or Pentium has not got. Put the C versions in their place.
  for f in floatdidf floatdisf floatdixf floatundidf floatundisf floatundixf; do
    "$BIN/clang" --target=$triple $flags --sysroot="$out" -O2 -c \
      "$LLVM_SRC/compiler-rt/lib/builtins/$f.c" -o "$bb/$f.o"
    "$BIN/llvm-ar" d "$lib" $("$BIN/llvm-ar" t "$lib" | grep "^$f\.S\.")
    "$BIN/llvm-ar" r "$lib" "$bb/$f.o"
  done
  ! "$BIN/llvm-objdump" -d "$lib" | grep -qw 'xmm[0-9]*' ||
    { echo "SSE instructions left in $lib" >&2; exit 1; }
fi
if [ "$BSD" = netbsd ]; then
  # NetBSD's driver links no runtime library on x86, PowerPC and SPARC:
  # NetBSD's libc has the builtins in it. So does this one. On m68k and
  # MIPS the driver also links libgcc and libgcc_eh.
  mkdir -p "$bb/objs"
  (cd "$bb/objs" && "$BIN/llvm-ar" x "$lib")
  "$BIN/llvm-ar" q "$out/usr/lib/libc.a" "$bb"/objs/*
  "$BIN/llvm-ranlib" "$out/usr/lib/libc.a"
  cp "$lib" "$out/usr/lib/libgcc.a"
  rm -f "$out/usr/lib/libgcc_eh.a"
  "$BIN/llvm-ar" rc "$out/usr/lib/libgcc_eh.a"
  crts="crti crtn crtbegin crtend"
elif [ "$BSD" = openbsd ]; then
  # OpenBSD's driver links -lcompiler_rt, and -lpthread for C++. The C
  # library is for one thread: libpthread.a is empty.
  cp "$lib" "$out/usr/lib/libcompiler_rt.a"
  rm -f "$out/usr/lib/libpthread.a"
  "$BIN/llvm-ar" rc "$out/usr/lib/libpthread.a"
  crts="crtbegin crtend"
else
  cp "$lib" "$out/usr/lib/libgcc.a"
  rm -f "$out/usr/lib/libgcc_eh.a"
  "$BIN/llvm-ar" rc "$out/usr/lib/libgcc_eh.a"
  crts="crti crtn crtbeginT crtend"
fi

# What else the driver links: the C++ runtime's start and end files (and
# on FreeBSD libgcc_eh), which a static C program doesn't need. picolibc's
# start code runs the constructors itself.
for f in $crts; do
  : | "$BIN/clang" --target=$triple $flags -x c -c - -o "$out/usr/lib/$f.o"
done

# The C++ library.
if [ "${CXXLIB:-yes}" != no ]; then
  BIN=$BIN LLVM_SRC=$LLVM_SRC TARGET=$triple FLAGS=$flags WORK=$WORK/libcxx \
    sh "$(dirname "$0")/../tools/build-libcxx.sh" "$out"
fi
echo "sysroot written to $out"
