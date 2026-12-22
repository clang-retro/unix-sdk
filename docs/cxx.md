# C++

The IRIX, Solaris, BSD and Linux (IA-64) sysroots have the C++ standard
library of LLVM:
libc++, libc++abi and libunwind. You can compile C++26 programs
(`-std=c++26`) and programs for all of the earlier standards. Exceptions
and RTTI operate.

    clang++ --target=i386-unknown-freebsd -march=i486 --sysroot=freebsd-sysroot \
      -std=c++26 -static hello.cpp -o hello

Use `clang++` to link. It adds `-lc++` and, on IRIX, the linker option that
the unwinder needs. For NetBSD on m68k, MIPS and little-endian MIPS, also
give `-stdlib=libc++`, because clang's default for these targets is
libstdc++.

## What you can use

| Part | IRIX | Solaris | BSDs | Linux (IA-64) |
|---|---|---|---|---|
| Exceptions, RTTI, coroutines | yes | yes | yes | yes |
| `<ranges>`, `<format>`, `<print>`, `<expected>`, `<mdspan>`, `<flat_map>` | yes | yes | yes | yes |
| iostreams, `<sstream>`, `<fstream>` | yes | yes | yes | yes |
| `<filesystem>` | yes | yes | yes | yes |
| `std::thread`, `std::jthread`, mutexes, futures, `<latch>`, `<barrier>` | yes | yes | yes | yes |
| `thread_local` (with destructors) | yes | yes | yes | yes |
| `std::random_device` | yes | yes | yes | yes |
| `std::chrono::steady_clock` | yes | yes | yes | yes |
| The `"C.UTF-8"` locale | yes | yes | yes | yes |
| Time zones (`std::chrono::tzdb`, with `-fexperimental-library`) | yes | yes | yes | yes |

The threads are user-mode threads on one kernel thread. They change only
when a thread blocks, sleeps or yields. The time zone database is the
file `tzdata.zi` of the sysroot: copy it to the target system. Refer to
[C++ details](cxx-details.md) for the limits and how each part operates.

## The test

`examples/cxx26test.cpp` checks each part of the table. The test scripts
of each system build it with `-O0` and `-O2` and run it in the emulator.
Set `CXXTEST=no` to skip it.

## Build the library

`build-sysroot.sh` of each system builds the library with
`tools/build-libcxx.sh`. Set `CXXLIB=no` to build a sysroot without it.
