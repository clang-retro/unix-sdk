---
hide:
  - navigation
---

# UNIX SDK

<!-- include README.md "" -->

## Licenses and vendor files

We wrote all of the files for this project. They are under the Apache
License v2.0 with LLVM Exceptions (refer to [License](license.md)), thus you can redistribute them. The C
library is [picolibc](https://github.com/clang-retro/picolibc). It has a
layer for each system that makes the system calls directly. Thus static
programs do not need files from the vendor.

Programs that link with the shared libraries of the system need the
headers and libraries of the system. You cannot redistribute these files.
Each system has a script that copies them from your copy of the system
into a different sysroot.

## IRIX

    BIN=.../bin LLVM_SRC=llvm PICOLIBC_SRC=picolibc \
      irix/build-sysroot.sh <bin>/../mips-sgi-irix
    clang --target=mips-sgi-irix6.5 -static hello.c -o hello           # o32
    clang --target=mips64-sgi-irix6.5 -mabi=n32 -static hello.c -o hello
    clang --target=mips64-sgi-irix6.5 -mabi=64 -static hello.c -o hello
    irix/tools/build-qemu-irix.sh qemu && qemu/qemu-irixn32 ./hello

See [irix/README.md](../irix/README.md).

## Solaris

    BIN=.../bin LLVM_SRC=llvm PICOLIBC_SRC=picolibc \
      solaris/build-sysroot.sh <bin>/../sparc-sun-solaris
    clang --target=sparc-sun-solaris -mcpu=v8 -static hello.c -o hello
    irix/tools/build-qemu-irix.sh qemu && qemu/qemu-solaris ./hello

For x86, `ARCH=i386` and `i386-pc-solaris`, `-march=i486` and
`qemu-solarisx86`.

See [solaris/README.md](../solaris/README.md).

## FreeBSD, NetBSD and OpenBSD

    BIN=.../bin LLVM_SRC=llvm PICOLIBC_SRC=picolibc \
      bsd/build-sysroot.sh freebsd-sysroot
    clang --target=i386-unknown-freebsd -march=i486 --sysroot=freebsd-sysroot \
      -static hello.c -o hello
    cc -o bsdrun bsd/tools/bsdrun.c && ./bsdrun ./hello

For NetBSD, `BSD=netbsd` and `i386-unknown-netbsd`, with `-fuse-ld=lld`.
For OpenBSD, `BSD=openbsd` and `i386-unknown-openbsd`, with
`-fuse-ld=lld`. Add `-no-pie` for OpenBSD 5.6 and earlier. For the other
CPUs, set `TARGET` (for example `TARGET=x86_64-unknown-netbsd`) and give
the CPU flags of [the targets table](bsd-using.md#the-targets).

See [Using the BSD SDK](bsd-using.md).

## Linux

    BIN=.../bin LLVM_SRC=llvm PICOLIBC_SRC=picolibc \
      linux/build-sysroot.sh linux-sysroot
    clang --target=ia64-unknown-linux-gnu --sysroot=linux-sysroot \
      -static hello.c -o hello
    bski -noconsole ./hello

The GNU binutils for `ia64-unknown-linux-gnu` and Ski must be on `PATH`.
`linux/tools/build-ia64-tools.sh` builds them. See
[Using the Linux SDK](linux-using.md).

## Haiku

    haiku/build-sysroot.sh haiku-sysroot
    clang++ --target=x86_64-unknown-haiku --sysroot=haiku-sysroot -fuse-ld=lld \
      haiku/examples/hello.cpp -lbe -o hello

Haiku's headers and libraries are free software, so the script gets them
from Haiku's package repositories. See [haiku/README.md](../haiku/README.md).
