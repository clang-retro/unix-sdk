# unix-sdk

[![built with clang-retro](https://clang-retro.github.io/assets/brand/badges/built-with.svg)](https://clang-retro.github.io/)
[![target: UNIX](https://clang-retro.github.io/assets/brand/badges/unix.svg)](https://clang-retro.github.io/unix-sdk/)

The UNIX SDK has sysroots, examples and tests for classic UNIX systems.
Use it with clang from [clang-retro/llvm](https://github.com/clang-retro/llvm).
Each system has its own directory:

| Directory | System | Targets | State |
|---|---|---|---|
| [`irix/`](irix/README.md) | SGI IRIX 5.3 and 6.x | `mips-sgi-irix` (o32), `mips64-sgi-irix` (n32, 64) | static programs work, tested in qemu-irix |
| [`solaris/`](solaris/README.md) | Solaris 2.5 to 11.4 | `sparc-sun-solaris` (32-bit SPARC, V8 and V8+), `i386-pc-solaris` (32-bit x86) | static programs work, tested in qemu-solaris and qemu-solarisx86 |
| [`bsd/`](bsd/README.md) | FreeBSD 3.0 and later, NetBSD 1.5 and later, OpenBSD 3.4 and later | `i386-unknown-freebsd`, `i386-unknown-netbsd`, `i386-unknown-openbsd` (32-bit x86) | static programs work, tested in bsdrun, and OpenBSD on its real kernels in QEMU |
| [`haiku/`](haiku/README.md) | Haiku R1 | `x86_64-unknown-haiku`, `i586-pc-haiku` | programs with Haiku's own libraries work, tested in Haiku in QEMU |

SCO UnixWare and OpenServer are next.

## Quick start

    BIN=.../bin LLVM_SRC=llvm PICOLIBC_SRC=picolibc \
      irix/build-sysroot.sh <bin>/../mips-sgi-irix
    clang --target=mips-sgi-irix6.5 -static hello.c -o hello

## Documentation

- [Quick start for each system](docs/index.md)
- [IRIX](irix/README.md), [Solaris](solaris/README.md),
  [FreeBSD, NetBSD and OpenBSD](bsd/README.md), [Haiku](haiku/README.md)
- [Documentation site](https://clang-retro.github.io/unix-sdk/)

## License

The SDK is under the Apache License v2.0 with LLVM Exceptions, the
license of the LLVM Project.
Refer to [LICENSE](LICENSE) and [docs/license.md](docs/license.md).
