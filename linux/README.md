# Linux

Static programs for Linux on IA-64 (Itanium), built with clang from
[clang-retro/llvm](https://github.com/clang-retro/llvm). The C library is
[picolibc](https://github.com/clang-retro/picolibc) with its Linux layer.
The sysroot also has libc++ for C++26, with exceptions. Nothing from
Linux or glibc is in the sysroot.

| Target | CPU | Kernels |
|---|---|---|
| `ia64-unknown-linux-gnu` | Itanium, Itanium 2 | 2.6 and later |

    BIN=.../bin LLVM_SRC=.../llvm PICOLIBC_SRC=.../picolibc \
      linux/build-sysroot.sh sysroot
    clang --target=ia64-unknown-linux-gnu --sysroot=sysroot -static \
      -O2 hello.c -o hello
    bski -noconsole ./hello

The IA-64 back end writes assembly only, thus the GNU binutils for
`ia64-unknown-linux-gnu` must be on `PATH`. The tests run the programs in
Ski, an IA-64 simulator.

Refer to [Using the Linux SDK](../docs/linux-using.md) and
[Running Linux programs](../docs/linux-running.md).
