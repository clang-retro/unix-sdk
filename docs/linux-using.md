# Using the Linux SDK

## The targets

| Target | CPU flags | CPU | `long`, pointers |
|---|---|---|---|
| `ia64-unknown-linux-gnu` | | Itanium, Itanium 2 | 64 bits |

The programs are static. They use the Linux system calls directly and
need no file from the Linux system. They run on Linux 2.6 and later.

Notes on IA-64:

- `long double` is the 80-bit extended format, in 16 bytes. This is the
  same as GCC and glibc on IA-64. `printf` and `scanf` accept it.
- `__int128` is not available.
- The IA-64 back end writes assembly only. clang runs
  `ia64-unknown-linux-gnu-as` and `ia64-unknown-linux-gnu-ld` (GNU
  binutils). Put them on `PATH`.
- C++: the sysroot has libc++, libc++abi and libunwind, with
  exceptions and RTTI, for C++26 and the earlier standards. Use
  `clang++`. Refer to [C++](cxx.md).
- POSIX threads: the threads are in user mode, on one kernel thread.
  A thread switch occurs only when a thread waits or sleeps.
- Shared libraries are not available yet.

## Build the sysroot

You need:

- clang and the LLVM tools from clang-retro/llvm, with the IA64 back end.
- A clang-retro/llvm checkout, for compiler-rt.
- A clang-retro/picolibc checkout.
- GNU binutils for `ia64-unknown-linux-gnu`, on `PATH`.
  `linux/tools/build-ia64-tools.sh` builds them.
- meson, ninja and cmake.

Then do this command:

    BIN=.../bin LLVM_SRC=.../llvm PICOLIBC_SRC=.../picolibc \
      linux/build-sysroot.sh sysroot

## What is in the sysroot

| File | Contents |
|---|---|
| `usr/include/` | picolibc's headers |
| `usr/lib/crt1.o` | picolibc's start code for Linux |
| `usr/lib/libc.a` | picolibc, with its Linux layer |
| `usr/lib/libm.a` | picolibc's math library |
| `usr/lib/libgcc.a` | compiler-rt's builtins: division, `long double` division and conversions |
| `usr/lib/crti.o`, `crtn.o`, `crtbegin.o`, `crtend.o`, `libgcc_eh.a` | empty files. The clang driver links them. |

All of the files can be redistributed. Nothing from Linux, glibc or GCC
is in the sysroot.

## Compile a program

    clang --target=ia64-unknown-linux-gnu --sysroot=sysroot -static \
      -O2 hello.c -o hello

GNU ld writes a warning that it ignores `-z relro`. You can ignore the
warning.

## The C library

picolibc's Linux layer makes the system calls with `break.i 0x100000`, as
the kernel's IA-64 ABI tells. The layer has these IA-64 parts:

- The numbers of the system calls, from the kernel's
  `arch/ia64/kernel/syscalls/syscall.tbl`.
- The `stat` structure of the IA-64 kernel. `stat`, `lstat` and `fstat`
  use `statx` first. When the kernel does not have `statx` (before Linux
  4.11), they use the old calls.
- `setjmp` and `longjmp`. They keep the register stack (`ar.bsp`,
  `ar.rnat`) and the preserved floating-point registers. `jmp_buf` has 64
  eight-byte words.
- The start code. It reads `argc`, `argv` and the environment from the
  stack, runs the constructors and calls `main`.

The C library is for one thread. It has no thread-local storage.
