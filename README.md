# unix-sdk

[![built with clang-retro](https://clang-retro.github.io/assets/brand/badges/built-with.svg)](https://clang-retro.github.io/)
[![target: UNIX](https://clang-retro.github.io/assets/brand/badges/unix.svg)](https://clang-retro.github.io/unix-sdk/)

The UNIX SDK lets you make programs for classic UNIX systems with clang
from [clang-retro/llvm](https://github.com/clang-retro/llvm). It
supports SGI IRIX, Solaris on SPARC and x86, FreeBSD, NetBSD, OpenBSD,
Linux on the Itanium, and Haiku. Each system has a sysroot with a C
library, the C++ library, examples and tests. You do not need files
from the vendors.

Completeness: IRIX 99%, Solaris 99%, BSDs 99%, Haiku 88% of the UNIX 98
interfaces ([how we measure it](docs/completeness.md))

## Get started

- [Install the compiler and the SDK](docs/install.md). One command
  installs them on Linux. A Docker image is also available.
- [Start a CMake project](docs/cmake.md).
- [Read the quick start for each system](docs/index.md).

## Documentation

- [IRIX](irix/README.md)
- [Solaris](solaris/README.md)
- [FreeBSD, NetBSD and OpenBSD](bsd/README.md)
- [Linux](linux/README.md)
- [Haiku](haiku/README.md)
- [C++](docs/cxx.md)
- [Documentation site](https://clang-retro.github.io/unix-sdk/)

## License

The SDK is under the Apache License v2.0 with LLVM Exceptions, the
license of the LLVM Project. Refer to [LICENSE](LICENSE) and [docs/license.md](docs/license.md).
