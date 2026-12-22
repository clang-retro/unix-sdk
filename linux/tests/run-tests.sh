#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build the examples for Linux on IA-64 (Itanium) and run them in Ski, the
# IA-64 simulator, which runs static Linux programs in user mode.
#
#   CC=.../bin/clang SYSROOT=... linux/tests/run-tests.sh [OUT]
#
# CC is clang from clang-retro/llvm (CXX, default $CC++, is clang++;
# CXXTEST=no skips the C++ tests) and SYSROOT the sysroot made by
# linux/build-sysroot.sh. The GNU binutils for ia64-unknown-linux-gnu and
# bski must be on PATH (linux/tools/build-ia64-tools.sh builds them). OUT
# (default ./tests-out) gets the programs and their output.
#
# ldtest prints the bits of long double and double results. The host's cc
# builds it too, and the output of the two must be the same: the x86 long
# double has the same 80-bit format.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-clang}
CXX=${CXX:-${CC}++}
: "${SYSROOT:?set SYSROOT}"
out=${1:-$PWD/tests-out}
mkdir -p "$out"
out=$(cd "$out" && pwd)
triple=ia64-unknown-linux-gnu
command -v bski >/dev/null || { echo "bski is not on PATH" >&2; exit 1; }
fail=0

ok() { echo "ok   $*"; }
bad() { echo "FAIL $*"; fail=1; }

# Run a program in Ski. -noconsole sends the console to stdout: without
# it, Ski tries to open an xterm when one is installed.
ski() { ABITEST=yes bski -noconsole "$@"; }

# name expected-status expected-text program args...
check() {
  name=$1 status=$2 text=$3 prog=$4
  shift 4
  set +e
  (cd "$out" && ski "$prog" "$@") >"$out/$name.log" 2>&1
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

# Build a program: name source flags... The compiler is $CC, or $cc
# when it is set (such as cc=$CXX for C++).
build() {
  name=$1 src=$2
  shift 2
  if ${cc:-$CC} --target=$triple --sysroot="$SYSROOT" -static -Wall -Werror "$@" \
    "$src" -o "$out/$name" 2>"$out/build-$name.log"; then
    ok "build $name"
  else
    bad "build $name"; cat "$out/build-$name.log"; return 1
  fi
}

for o in -O0 -O2 -Os; do
  build abitest$o "$here/examples/abitest.c" $o &&
    check abitest$o 0 "abitest: destructor ran" "./abitest$o" one "two words"
done
build hello "$here/examples/hello.c" -O2 &&
  check hello 0 "Hello, world from ./hello! 42 123456789 3.25" ./hello

# The exit status gets back to the caller.
printf 'int main(void) { return 3; }\n' >"$out/exit3.c"
build exit3 "$out/exit3.c" -O2 && check exit3 3 "" ./exit3

# Long double and double arithmetic agree with the x86 host.
for o in -O0 -O2; do
  if build ldtest$o "$here/examples/ldtest.c" $o; then
    ${HOSTCC:-cc} $o -o "$out/ldtest-host" "$here/examples/ldtest.c"
    "$out/ldtest-host" >"$out/ldtest-host.txt"
    check ldtest$o 0 "printf 3.333333 3.333" "./ldtest$o"
    if cmp -s "$out/ldtest-host.txt" "$out/ldtest$o.log"; then
      ok "ldtest$o output is the same as on the host"
    else
      bad "ldtest$o output is not the same as on the host"
      diff "$out/ldtest-host.txt" "$out/ldtest$o.log" | head -10
    fi
  fi
done

# C++26 with libc++, exceptions and RTTI: the general test of the SDKs (with
# the time zone database of the sysroot, TZDIR) and the checks for the IA-64
# code generator.
if [ "${CXXTEST:-yes}" != no ]; then
  TZDIR=$(cd "$SYSROOT" && pwd)/usr/share/zoneinfo
  export TZDIR
  for o in -O0 -O2; do
    cc=$CXX build cxx26test$o "$here/../examples/cxx26test.cpp" -std=c++26 -fexperimental-library $o &&
      check cxx26test$o 0 "cxx26test: static destructor ran" "./cxx26test$o"
  done
  for o in -O0 -O1 -O2 -Os; do
    cc=$CXX build ia64cxx$o "$here/examples/ia64cxx.cpp" -std=c++26 $o &&
      check ia64cxx$o 0 "ia64cxx: " "./ia64cxx$o"
  done
fi
exit $fail
