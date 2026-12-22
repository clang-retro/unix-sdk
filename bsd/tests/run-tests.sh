#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build the examples for FreeBSD, NetBSD or OpenBSD on 32-bit x86 and run
# them in bsdrun (bsd/tools/bsdrun.c, which runs static i386 BSD programs
# on Linux).
#
#   BSD=... CC=.../bin/clang SYSROOT=... BSDRUN=... bsd/tests/run-tests.sh [OUT]
#
# CC is clang from clang-retro/llvm (CXX, default $CC++, is clang++; CXXTEST=no
# skips the C++ test) and SYSROOT the sysroot made by
# build-sysroot.sh for BSD (freebsd, the default, netbsd or openbsd). BSDRUN is
# the bsdrun program (default: built from bsd/tools/bsdrun.c with the
# host's cc into OUT). OUT (default ./tests-out) gets the programs and
# their output.
#
# The tests build for the i486, and a program for clang's default CPU (the
# Pentium 4) too. For OpenBSD they build static PIE programs (clang's
# default there) and -no-pie ones, and run abitest as each OpenBSD
# release that changed the system calls (bsdrun -r).
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-clang}
CXX=${CXX:-${CC}++}
: "${SYSROOT:?set SYSROOT}"
out=${1:-$PWD/tests-out}
mkdir -p "$out"
out=$(cd "$out" && pwd)
if [ -z "${BSDRUN:-}" ]; then
  BSDRUN=$out/bsdrun
  ${HOSTCC:-cc} -O2 -Wall -o "$BSDRUN" "$here/tools/bsdrun.c"
fi
BSD=${BSD:-freebsd}
BSDRUN_FLAGS=
case $BSD in
freebsd) brand='FreeBSD (ELF OS/ABI 9)' ;;
netbsd) brand='NetBSD (its ident note)' ;;
openbsd) brand='OpenBSD (ELF OS/ABI 12 and its ident note)' ;;
*) echo "BSD must be freebsd, netbsd or openbsd" >&2; exit 1 ;;
esac
fail=0

ok() { echo "ok   $*"; }
bad() { echo "FAIL $*"; fail=1; }

# name expected-status expected-text program args...
check() {
  name=$1 status=$2 text=$3 prog=$4
  shift 4
  set +e
  (cd "$out" && ABITEST=yes "$BSDRUN" $BSDRUN_FLAGS "$prog" "$@") >"$out/$name.log" 2>&1
  got=$?
  set -e
  if [ $got -ne "$status" ]; then
    bad "$name (exit status $got, not $status)"; tail -5 "$out/$name.log"
  elif grep -q FAIL "$out/$name.log"; then
    bad "$name"; grep FAIL "$out/$name.log"
  elif [ -n "$text" ] && ! grep -qF "$text" "$out/$name.log"; then
    bad "$name (no \"$text\")"; tail -5 "$out/$name.log"
  else
    ok "$name"
  fi
}

flags="--target=i386-unknown-$BSD --sysroot=$SYSROOT -fuse-ld=lld -static -Wall -Werror"
for o in -O0 -O2 -Os; do
  n=$BSD$o
  if $CC $flags -march=i486 $o "$here/examples/abitest.c" -o "$out/abitest$n"; then
    ok "build abitest$n"
    check "abitest$n" 0 "abitest: destructor ran" "./abitest$n" one "two words"
  else
    bad "build abitest$n"
  fi
done
if $CC $flags -march=i486 -O2 "$here/examples/hello.c" -o "$out/hello-$BSD"; then
  ok "build hello-$BSD"
  check "hello-$BSD" 0 "Hello, world from ./hello-$BSD! 42 123456789 3.25" "./hello-$BSD"
else
  bad "build hello-$BSD"
fi
# The exit status gets back to the caller.
printf 'int main(void) { return 3; }\n' >"$out/exit3.c"
if $CC $flags -march=i486 -O2 "$out/exit3.c" -o "$out/exit3-$BSD"; then
  check "exit3-$BSD" 3 "" "./exit3-$BSD"
else
  bad "build exit3-$BSD"
fi
# clang's default CPU (the Pentium 4) links with the i486 library too.
if $CC $flags -O2 "$here/examples/abitest.c" -o "$out/abitest-p4"; then
  ok "build abitest-p4"
  check "abitest-p4" 0 "abitest: destructor ran" "./abitest-p4" one "two words"
else
  bad "build abitest-p4"
fi
if [ "$BSD" = openbsd ]; then
  # -no-pie programs, which every OpenBSD release from 3.4 runs (static
  # PIE ones need 5.3 or later).
  if $CC $flags -march=i486 -no-pie -O2 "$here/examples/abitest.c" -o "$out/abitest-nopie"; then
    ok "build abitest-nopie"
    check "abitest-nopie" 0 "abitest: destructor ran" "./abitest-nopie" one "two words"
  else
    bad "build abitest-nopie"
  fi
  # Each release whose system calls differ: 3.4, 3.6, 5.5, 5.9 and 7.1.
  for rev in 200311 200411 201405 201605 202204; do
    BSDRUN_FLAGS="-r $rev"
    for prog in abitest$BSD-O2 abitest-nopie; do
      check "$prog-osrev$rev" 0 "abitest: destructor ran" "./$prog" one "two words"
    done
    BSDRUN_FLAGS=
  done
fi
# C++26 with libc++, exceptions and RTTI (examples/cxx26test.cpp), with
# the time zone database of the sysroot (TZDIR).
if [ "${CXXTEST:-yes}" != no ]; then
  TZDIR=$(cd "$SYSROOT" && pwd)/usr/share/zoneinfo
  export TZDIR
  for o in -O0 -O2; do
    n=$BSD$o
    if $CXX $flags -march=i486 -std=c++26 -fexperimental-library $o "$here/../examples/cxx26test.cpp" -o "$out/cxx26test$n"; then
      ok "build cxx26test$n"
      check "cxx26test$n" 0 "cxx26test: static destructor ran" "./cxx26test$n"
    else
      bad "build cxx26test$n"
    fi
  done
fi
# The programs are branded as the kernel wants.
if [ "$BSD" = freebsd ]; then
  od -An -tx1 -j7 -N1 "$out/hello-$BSD" | grep -q '09'
elif [ "$BSD" = openbsd ]; then
  od -An -tx1 -j7 -N1 "$out/hello-$BSD" | grep -q '0c' && grep -q OpenBSD "$out/hello-$BSD"
else
  grep -q NetBSD "$out/hello-$BSD"
fi && ok "hello-$BSD is branded $brand" || bad "hello-$BSD is not branded $brand"
exit $fail
