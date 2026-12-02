#!/bin/sh
# SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
# Copyright (c) 2026 clang-retro contributors
#
# Build the examples for OpenBSD on 32-bit x86 and run them on real
# OpenBSD kernels: the installer kernel (bsd.rd) of each OpenBSD/i386
# install CD given, booted in qemu-system-i386 by tools/openbsd-vm.py.
#
#   CC=.../bin/clang SYSROOT=... bsd/tests/run-openbsd-vm.sh OUT CDISO...
#
# CC is clang from clang-retro/llvm and SYSROOT the sysroot made by
# build-sysroot.sh with BSD=openbsd. OUT gets the programs and the console
# output of each CD (OUT/console-cdXY.log). CDISO is cdXY.iso from an
# OpenBSD mirror, for example
# https://cdn.openbsd.org/pub/OpenBSD/8.0/i386/cd80.iso (OpenBSD is free
# software); bsd/tools/fetch-openbsd-cd.sh gets them.
#
# Each program is built as a static PIE (clang's default on OpenBSD,
# which OpenBSD 5.7 and later can run) and with -no-pie (all releases).
set -e
here=$(cd "$(dirname "$0")/.." && pwd)
CC=${CC:-clang}
: "${SYSROOT:?set SYSROOT}"
out=${1:?usage: run-openbsd-vm.sh OUT CDISO...}
shift
[ $# -gt 0 ] || { echo "usage: run-openbsd-vm.sh OUT CDISO..." >&2; exit 2; }
mkdir -p "$out/progs"
out=$(cd "$out" && pwd)
p=$out/progs
fail=0

ok() { echo "ok   $*"; }
bad() { echo "FAIL $*"; fail=1; }

# The programs, and the guest script that runs them. Each run prints
# "=== NAME", the program's output, and "=== status N".
flags="--target=i386-unknown-openbsd --sysroot=$SYSROOT -fuse-ld=lld -static -Wall -Werror"
printf '#!/bin/sh\n' >"$p/run.sh"
: >"$out/tests.txt"
# name expected-status expected-text pie|nopie source cflags... -- args...
add() {
  name=$1 status=$2 text=$3 kind=$4 src=$5
  shift 5
  cflags=""
  while [ $# -gt 0 ] && [ "$1" != -- ]; do cflags="$cflags $1"; shift; done
  [ $# -gt 0 ] && shift
  args="$*"
  [ "$kind" = nopie ] && cflags="$cflags -no-pie"
  if $CC $flags $cflags "$src" -o "$p/$name"; then
    ok "build $name"
  else
    bad "build $name"
    return 0
  fi
  echo "echo '=== $name'; ABITEST=yes /mnt/$name $args; echo \"=== status \$?\"" >>"$p/run.sh"
  printf '%s|%s|%s|%s\n' "$name" "$status" "$kind" "$text" >>"$out/tests.txt"
}
printf 'int main(void) { return 3; }\n' >"$out/exit3.c"
for kind in pie nopie; do
  for o in -O0 -O2 -Os; do
    add "abitest-$kind$o" 0 "abitest: destructor ran" $kind "$here/examples/abitest.c" \
      -march=i486 $o -- one "'two words'"
  done
  add "abitest-p4-$kind" 0 "abitest: destructor ran" $kind "$here/examples/abitest.c" -O2 -- one "'two words'"
  add "hello-$kind" 0 "Hello, world from /mnt/hello-$kind! 42 123456789 3.25" $kind \
    "$here/examples/hello.c" -march=i486 -O2
  add "exit3-$kind" 3 "" $kind "$out/exit3.c" -march=i486 -O2
  add "posixtest-$kind" 0 "posixtest: done, 0 failures" $kind "$here/../examples/posixtest.c" \
    -march=i486 -O2
done
chmod +x "$p/run.sh"

for cd in "$@"; do
  rel=$(basename "$cd" .iso)
  log=$out/console-$rel.log
  echo "--- $rel"
  # The kernels of 5.6 and 5.7 panic on QEMU's MP table.
  case $rel in
  cd56|cd57) ukc="disable mpbios" ;;
  *) ukc= ;;
  esac
  set +e
  OPENBSD_VM_UKC=$ukc python3 "$here/tools/openbsd-vm.py" "$cd" "$p" "/mnt/run.sh" >"$log"
  vm=$?
  set -e
  if [ $vm -eq 124 ] || ! grep -q '^=== ' "$log"; then
    bad "$rel: the VM did not run the programs"; tail -20 "$log"
    continue
  fi
  # Static PIE needs OpenBSD 5.7 or later (cd57.iso and on): older
  # kernels run a position-independent program only with a dynamic linker.
  num=${rel#cd}
  while IFS='|' read -r name status kind text; do
    if [ "$kind" = pie ] && [ "$num" -lt 57 ]; then
      continue
    fi
    body=$(awk -v n="=== $name" '$0 == n {on = 1; next} on && /^=== status / {print; exit} on {print}' "$log")
    got=$(printf '%s\n' "$body" | sed -n 's/^=== status //p')
    if [ "$got" != "$status" ]; then
      bad "$rel $name (exit status ${got:-none}, not $status)"; printf '%s\n' "$body" | tail -5
    elif printf '%s\n' "$body" | grep -q FAIL; then
      bad "$rel $name"; printf '%s\n' "$body" | grep FAIL
    elif [ -n "$text" ] && ! printf '%s\n' "$body" | grep -qF "$text"; then
      bad "$rel $name (no \"$text\")"; printf '%s\n' "$body" | tail -5
    else
      ok "$rel $name"
    fi
  done <"$out/tests.txt"
done
exit $fail
