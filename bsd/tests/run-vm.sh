#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build the examples for a BSD target and, if a system is given, run them
# on the real kernel of that BSD in QEMU (tools/bsd-vm.py).
#
#   TARGET=... CC=.../bin/clang SYSROOT=... bsd/tests/run-vm.sh OUT [SYSTEM MEDIA]
#
# TARGET is the target triple (for example mipsel-unknown-netbsd), CC is
# clang from clang-retro/llvm (CXX, default $CC++, is clang++; CXXTEST=no
# skips the C++ test) and SYSROOT the sysroot made by
# build-sysroot.sh for TARGET. OUT gets the programs (OUT/progs) and the
# console output (OUT/console.log). SYSTEM and MEDIA are the arguments of
# bsd-vm.py; tools/fetch-bsd-media.sh gets MEDIA. Without them, the script
# only builds the programs.
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-clang}
CXX=${CXX:-${CC}++}
: "${TARGET:?set TARGET}" "${SYSROOT:?set SYSROOT}"
out=${1:?usage: run-vm.sh OUT [SYSTEM MEDIA]}
system=$2 media=$3
mkdir -p "$out/progs"
out=$(cd "$out" && pwd)
p=$out/progs
fail=0

# Report a passed test.
ok() { echo "ok   $*"; }
# Report a failed test, and make the script fail.
bad() { echo "FAIL $*"; fail=1; }

# The flags that each program needs for the CPU: the same as the library.
case ${TARGET%%-*} in
i386) cpuflags=-march=i486 ;;
m68k) cpuflags="-m68020 -mcmodel=large" ;;
sparc) cpuflags=-mcpu=v8 ;;
mips|mipsel) cpuflags="-march=mips1 -mllvm -enable-shrink-wrap=false" ;;
*) cpuflags= ;;
esac
# -s: no symbols and debug information, which makes the upload faster.
flags="--target=$TARGET --sysroot=$SYSROOT -fuse-ld=lld -static -s -Wall -Werror $cpuflags"
# OpenBSD 5.7 and later run static PIE (clang's default there); older
# releases need -no-pie. The tests build the programs that all can run.
case $TARGET in
*-openbsd) flags="$flags -no-pie" ;;
esac

# The programs, and the guest script that runs them. Each run prints
# "=== NAME", the program's output, and "=== status N".
# The first line ends the shell prompt's line.
printf '#!/bin/sh\necho\n' >"$p/run.sh"
: >"$out/tests.txt"
# Build a program and add it to the guest script.
# name expected-status expected-text source cflags... -- args...
add() {
  name=$1 status=$2 text=$3 src=$4
  shift 4
  cflags=""
  while [ $# -gt 0 ] && [ "$1" != -- ]; do cflags="$cflags $1"; shift; done
  [ $# -gt 0 ] && shift
  args="$*"
  if ${compiler:-$CC} $flags $cflags "$src" -o "$p/$name"; then
    ok "build $name"
  else
    bad "build $name"
    return 0
  fi
  echo "echo '=== $name'; ABITEST=yes ${runenv:-}./$name $args; echo \"=== status \$?\"" >>"$p/run.sh"
  printf '%s|%s|%s\n' "$name" "$status" "$text" >>"$out/tests.txt"
}
printf 'int main(void) { return 3; }\n' >"$out/exit3.c"
for o in -O0 -O2 -Os; do
  add "abitest$o" 0 "abitest: destructor ran" "$here/examples/abitest.c" $o -- one "'two words'"
done
add hello 0 "Hello, world from ./hello! 42 123456789 3.25" "$here/examples/hello.c" -O2
add exit3 3 "" "$out/exit3.c" -O2
add posixtest 0 "posixtest: done, 0 failures" "$here/../examples/posixtest.c" -O2
# C++26 with libc++ (examples/cxx26test.cpp). The time zone database
# (tzdata.zi) goes into the VM with the programs. On m68k and MIPS,
# clang's NetBSD default is libstdc++, so -stdlib=libc++ is necessary.
if [ "${CXXTEST:-yes}" != no ]; then
  compiler=$CXX runenv="TZDIR=. "
  cp "$SYSROOT/usr/share/zoneinfo/tzdata.zi" "$p/"
  add cxx26test 0 "cxx26test: static destructor ran" "$here/../examples/cxx26test.cpp" \
    -stdlib=libc++ -std=c++26 -fexperimental-library -O2
  compiler= runenv=
fi

[ -n "$system" ] || exit $fail

log=$out/console.log
set +e
python3 "$here/tools/bsd-vm.py" "$system" "$media" "$p" >"$log"
vm=$?
set -e
if [ $vm -eq 124 ] || ! grep -q '^=== ' "$log"; then
  bad "$system: the VM did not run the programs"; tail -20 "$log"
  exit 1
fi
while IFS='|' read -r name status text; do
  body=$(awk -v n="=== $name" '$0 == n {on = 1; next} on && /^=== status / {print; exit} on {print}' "$log")
  got=$(printf '%s\n' "$body" | sed -n 's/^=== status //p')
  if [ "$got" != "$status" ]; then
    bad "$system $name (exit status ${got:-none}, not $status)"; printf '%s\n' "$body" | tail -5
  elif printf '%s\n' "$body" | grep -q FAIL; then
    bad "$system $name"; printf '%s\n' "$body" | grep FAIL
  elif [ -n "$text" ] && ! printf '%s\n' "$body" | grep -qF "$text"; then
    bad "$system $name (no \"$text\")"; printf '%s\n' "$body" | tail -5
  else
    ok "$system $name"
  fi
done <"$out/tests.txt"
exit $fail
