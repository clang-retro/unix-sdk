# The BSDs

Static programs for FreeBSD, NetBSD and OpenBSD, built with clang from
[clang-retro/llvm](https://github.com/clang-retro/llvm). The C library is
[picolibc](https://github.com/clang-retro/picolibc) with its BSD layer.
Nothing from the BSDs is in the sysroot.

| BSD | CPUs |
|---|---|
| FreeBSD | 32-bit x86 (3.0 and later), x86-64, 32-bit PowerPC |
| NetBSD | 32-bit x86 (1.5 and later), x86-64, 68020 and later, 32-bit PowerPC, SPARC (V8), MIPS I (big and little endian) |
| OpenBSD | 32-bit x86 (3.4 and later), x86-64, 32-bit PowerPC, SPARC (V8) |

    TARGET=mipsel-unknown-netbsd BIN=.../bin LLVM_SRC=.../llvm \
      PICOLIBC_SRC=.../picolibc bsd/build-sysroot.sh sysroot
    clang --target=mipsel-unknown-netbsd -march=mips1 -fuse-ld=lld \
      --sysroot=sysroot -static -O2 hello.c -o hello

The tests run the programs in bsdrun (32-bit x86, on Linux) and on the
real kernels of the BSDs in QEMU.

Refer to [Using the BSD SDK](../docs/bsd-using.md) and
[Running BSD programs](../docs/bsd-running.md).
