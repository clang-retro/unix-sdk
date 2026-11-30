# The BSDs

Programs for FreeBSD 3.0 and later, NetBSD 1.5 and later and OpenBSD 3.4
and later on 32-bit x86, built with clang from
[clang-retro/llvm](https://github.com/clang-retro/llvm). This directory
has:

- `build-sysroot.sh`: builds the sysroot for static programs, with
  [picolibc](https://github.com/clang-retro/picolibc) and its BSD layer
  (startup code, files, `stat`, `malloc`, time, errors) and the
  compiler-rt builtins;
- `examples/`: `hello.c`, and `abitest.c`, which checks the code generator
  and the C library;
- `tools/bsdrun.c`: runs static i386 FreeBSD, NetBSD and OpenBSD
  programs on Linux, for testing;
- `tests/run-tests.sh`: builds the examples and runs them in bsdrun;
- `tools/openbsd-vm.py`, `tools/fetch-openbsd-cd.sh` and
  `tests/run-openbsd-vm.sh`: run the OpenBSD programs on the real kernels
  of OpenBSD releases, in QEMU.

## The target

| Target | CPU | Runs on |
|---|---|---|
| `--target=i386-unknown-freebsd -march=i486` | i486, x87 | every PC FreeBSD runs on |
| `--target=i386-unknown-freebsd` | Pentium 4 (SSE2) | Pentium 4 and later |
| `--target=i386-unknown-netbsd` | i486, x87 | every PC NetBSD runs on |
| `--target=i386-unknown-openbsd -march=i486` | i486, x87 | every PC OpenBSD runs on |
| `--target=i386-unknown-openbsd` | Pentium (i586) | Pentium and later |

The library is built for the i486, and links with all of them; without
`-march`, clang builds for the Pentium 4 on FreeBSD, the i486 on NetBSD
and the Pentium on OpenBSD. `long` and pointers are 32 bits, `off_t` is 64 bits in the system
calls, and `long double` is the x87's 80-bit format, as on the BSDs.

## Using it

Build the sysroot (a minute or two) anywhere, and pass it with
`--sysroot`:

    BIN=.../bin LLVM_SRC=.../llvm PICOLIBC_SRC=.../picolibc \
      bsd/build-sysroot.sh .../i386-unknown-freebsd
    BSD=netbsd BIN=.../bin LLVM_SRC=.../llvm PICOLIBC_SRC=.../picolibc \
      bsd/build-sysroot.sh .../i386-unknown-netbsd
    BSD=openbsd BIN=.../bin LLVM_SRC=.../llvm PICOLIBC_SRC=.../picolibc \
      bsd/build-sysroot.sh .../i386-unknown-openbsd

`BIN` is the toolchain's `bin/` directory (clang and the LLVM tools, with
the X86 back end), `LLVM_SRC` a clang-retro/llvm checkout (for
compiler-rt) and `PICOLIBC_SRC` a clang-retro/picolibc checkout. It needs
meson, ninja and cmake. Then:

    clang --target=i386-unknown-freebsd -march=i486 \
      --sysroot=.../i386-unknown-freebsd -static -O2 hello.c -o hello
    clang --target=i386-unknown-netbsd -fuse-ld=lld \
      --sysroot=.../i386-unknown-netbsd -static -O2 hello.c -o hello
    clang --target=i386-unknown-openbsd -fuse-ld=lld \
      --sysroot=.../i386-unknown-openbsd -static -O2 hello.c -o hello
    clang --target=i386-unknown-openbsd -fuse-ld=lld -no-pie \
      --sysroot=.../i386-unknown-openbsd -static -O2 hello.c -o hello

clang's FreeBSD driver links with `ld.lld`, as on FreeBSD itself: `crt1.o`,
`libc.a` and `libgcc.a`, which is compiler-rt's builtins, as it is on
FreeBSD. The NetBSD driver needs `-fuse-ld=lld` (it looks for GNU ld
otherwise) and links `crt0.o` and `libc.a`, which has the builtins in it,
as NetBSD's does. The program is an ordinary static ELF executable,
branded FreeBSD in its ELF header, NetBSD by its ident note, or OpenBSD
by both: copy it to a FreeBSD, NetBSD or OpenBSD machine and run it.

### OpenBSD

The OpenBSD driver also needs `-fuse-ld=lld`. It links `crt0.o`, or
`rcrt0.o` for a static PIE, then `libc.a` and `libcompiler_rt.a` (the
builtins), as on OpenBSD.

- A static program on OpenBSD is position-independent (PIE) by default.
  OpenBSD 5.7 and later can run it. For OpenBSD 3.4 to 5.6, add
  `-no-pie`. A `-no-pie` program runs on all releases.
- OpenBSD does not keep old system calls. OpenBSD 3.6, 5.5, 5.9 and 7.1
  changed some of their numbers, and 3.6 and 5.5 changed `struct stat`
  and `struct timeval` (5.5 made `time_t` 64 bits). At startup the C
  library reads the release from the kernel (`sysctl kern.osrevision`)
  and uses the calls of that release. Thus one program runs on OpenBSD
  3.4 to 8.0.
- OpenBSD 7.5 and later accept a system call from a static program only
  from the place that the program's `.openbsd.syscalls` section gives
  for that call. The C library makes all of its calls from one place, and
  its section gives that place for each call. lld makes the
  `PT_OPENBSD_SYSCALLS` program header from it.
- clang uses the stack protector by default on OpenBSD. The C library
  has `__guard_local`, which the kernel fills with random bytes, and
  `__stack_smash_handler`.

### What works

- `printf` and the rest of stdio, with floating point and `long double`,
  `malloc`, the string and math functions, `setjmp`, static constructors
  and destructors, `argv`, `environ` and the exit status.
- Files: `open`, `read`, `write`, `lseek`, `close`, `stat`, `fstat`,
  `lstat`, `isatty`, `unlink`, `rename`, `mkdir`, `rmdir`, `chdir`,
  `access`. The BSD error numbers become `errno` values.
- `time`, `gettimeofday`, `getpid`, `kill`, `raise`.
- 64-bit arithmetic, from the builtins.
- FreeBSD 3.0 to the current releases: the C library makes the 4.4BSD
  system calls, with the old `stat` and `lseek`, which FreeBSD 12 and 7
  and later keep under `COMPAT_FREEBSD11` and `COMPAT_FREEBSD6` (in the
  GENERIC kernel). A 64-bit FreeBSD runs them too (`COMPAT_FREEBSD32`).
- NetBSD 1.5 to the current releases: the old `stat` (`__stat13`) and a
  32-bit `gettimeofday`, which NetBSD 3.0 and 5.0 and later keep under
  `COMPAT_30` and `COMPAT_50` (in GENERIC).
- OpenBSD 3.4 to 8.0: tested on the real kernels of 3.4, 3.5, 3.6, 4.0,
  4.5, 5.0, 5.2 to 5.9, 6.0, 6.5, 6.6, 6.7, 7.0, 7.1, 7.3, 7.4, 7.5, 7.9
  and 8.0 (see [Running programs](#running-programs)).

### Not there yet

- No `getcwd`, directories (`opendir`), `fork`/`exec`, signals from the
  kernel, sockets or threads: the BSD layer makes only the system calls
  above.
- FreeBSD and NetBSD are tested only in bsdrun, not yet on a real
  machine.
- FreeBSD 2.x, NetBSD 1.4 and earlier, and OpenBSD 3.3 and earlier used
  a.out, not ELF: not supported.
- A `-current` OpenBSD snapshot between two releases can have new
  system call numbers before its `kern.osrevision` changes.
- Linking against the BSDs' own shared libraries isn't done.
- C++ (libc++) isn't built for the BSDs yet.

## Running programs

bsdrun runs static 32-bit FreeBSD, NetBSD and OpenBSD programs on an x86
Linux machine, without a BSD system. It tells them apart by the ELF
brand (FreeBSD or OpenBSD) or the NetBSD note. Linux loads the program itself (a static i386
ELF program needs nothing from the OS to load), and bsdrun follows it with
`ptrace`: at each system call it puts the Linux call that does the same
work in the registers, then gives the result back the BSD way, with the
carry flag, BSD error numbers and BSD structures. It needs a Linux host
that runs 32-bit programs (most x86-64 ones do) and allows `ptrace`.

    cc -O2 -o bsdrun bsd/tools/bsdrun.c
    ./bsdrun ./hello
    ./bsdrun -v ./hello      # print each system call
    ./bsdrun -r 200311 ./hello   # an OpenBSD program, as on OpenBSD 3.4

It translates only the calls the C library above makes; any other fails
with `ENOSYS`. An OpenBSD program asks for the release: bsdrun says 8.0,
or the `kern.osrevision` value given with `-r` (200311 for 3.4, 200411
for 3.6, 201405 for 5.5, 201605 for 5.9, 202204 for 7.1), and gives the
program the calls and structures of that release. For a static PIE,
bsdrun grows the heap itself, because Linux puts the `brk` area away
from such a program. To run programs on a whole BSD system, QEMU's
`qemu-system-i386` (or a virtual machine) runs FreeBSD or NetBSD itself.

The tests build `abitest` at -O0, -O2 and -Os, `hello` and a program that
exits with status 3 for the i486, `abitest` for the Pentium 4, and run
them in bsdrun (which they build with the host's `cc`):

    CC=.../bin/clang SYSROOT=.../i386-unknown-freebsd bsd/tests/run-tests.sh
    BSD=netbsd CC=.../bin/clang SYSROOT=.../i386-unknown-netbsd bsd/tests/run-tests.sh
    BSD=openbsd CC=.../bin/clang SYSROOT=.../i386-unknown-openbsd bsd/tests/run-tests.sh

For OpenBSD, the tests also build `-no-pie` programs, and run `abitest`
as each release that changed the system calls.

### On real OpenBSD kernels

OpenBSD is free software, so its install CDs can be downloaded and
passed on. `run-openbsd-vm.sh` boots the installer kernel (`bsd.rd`) of
each CD in `qemu-system-i386` and runs the tests there: `abitest` at
-O0, -O2 and -Os, `abitest` for the Pentium, `hello` and the exit status,
each as a static PIE (on 5.7 and later) and with `-no-pie`. It needs
`qemu-system-i386`, `xorriso` and `mkfs.fat`, and uses KVM if it can.

    cds=$(bsd/tools/fetch-openbsd-cd.sh cds 3.4 5.5 8.0)
    CC=.../bin/clang SYSROOT=.../i386-unknown-openbsd \
      bsd/tests/run-openbsd-vm.sh tests-out $cds

`tools/openbsd-vm.py` does the work for one CD. The boot loader uses the
PC screen and keyboard. The script reads the screen through the QEMU
monitor and types `set tty com0`, so that the kernel and the installer
use the serial line. Then it selects the installer's shell, mounts the
programs (on a second CD) on `/mnt` and an empty MS-DOS disk on `/tmp`,
and runs `/mnt/run.sh` in `/tmp`. The CI runs the releases that changed
the system calls or what a static program needs: 3.4, 3.6, 5.5, 5.7,
5.9, 6.7, 7.1, 7.5 and 8.0.
