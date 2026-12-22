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
| [`bsd/`](bsd/README.md) | FreeBSD, NetBSD and OpenBSD | 32-bit x86, x86-64, 32-bit PowerPC, 68k (NetBSD), SPARC, MIPS (NetBSD) | static programs work, tested in bsdrun and on the real kernels in QEMU |
| [`linux/`](linux/README.md) | Linux 2.6 and later | `ia64-unknown-linux-gnu` (Itanium) | static programs work, tested in the Ski simulator |
| [`haiku/`](haiku/README.md) | Haiku R1 | `x86_64-unknown-haiku`, `i586-pc-haiku` | programs with Haiku's own libraries work, tested in Haiku in QEMU |

SCO UnixWare and OpenServer are next.

The IRIX, Solaris, BSD and Linux (IA-64) sysroots have the C++ library of
LLVM (libc++): C++26 with exceptions, RTTI, threads and `<filesystem>`. Refer to
[C++](docs/cxx.md).

Completeness: IRIX 99%, Solaris 99%, BSDs 99%, Haiku 88% of the UNIX 98
interfaces. Refer to [Completeness](docs/completeness.md).

## Quick start

Install the compiler and the IRIX, Solaris and BSD sysroots with one command
(Linux x86_64):

```sh
curl -fsSL https://clang-retro.github.io/install.sh | sh -s -- irix solaris bsd
export PATH="$HOME/.local/opt/clang-retro/bin:$PATH"
clang --config=irixn32.cfg -O2 hello.c -o hello
clang --config=solaris.cfg -O2 hello.c -o hello
clang --config=freebsd.cfg -O2 hello.c -o hello
```

Or use the Docker image (any host that runs Docker):

```sh
docker run --rm -v "$PWD:/src" ghcr.io/clang-retro/irix clang --config=irixn32.cfg -O2 hello.c -o hello
```

Refer to [Installing](docs/install.md) for all of the options.

To start a CMake project, use the [CMake template](https://github.com/clang-retro/cmake-template):

```sh
cmake -B build -DCLANG_RETRO_TARGET=irixn32
cmake --build build
```

Refer to [Start a CMake project](docs/cmake.md).

## Documentation

- [Installing](docs/install.md)
- [Quick start for each system](docs/index.md)
- [C++](docs/cxx.md)
- [IRIX](irix/README.md), [Solaris](solaris/README.md),
  [FreeBSD, NetBSD and OpenBSD](bsd/README.md), [Linux](linux/README.md), [Haiku](haiku/README.md)
- [Documentation site](https://clang-retro.github.io/unix-sdk/)

## License

The SDK is under the Apache License v2.0 with LLVM Exceptions, the
license of the LLVM Project.
Refer to [LICENSE](LICENSE) and [docs/license.md](docs/license.md).
