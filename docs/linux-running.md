# Running Linux programs

The tests run the programs in Ski, an IA-64 simulator. You can also copy
the programs to an IA-64 machine with Linux and run them there.

## What the tests run on

| Target | Where the tests run |
|---|---|
| `ia64-unknown-linux-gnu` | Ski (`bski`), in user mode |

## Ski

Ski (<https://github.com/trofi/ski>) simulates an IA-64 CPU. `bski` runs a
static IA-64 Linux program on an x86-64 Linux host. It does the system
calls of the program with the system calls of the host.

`linux/tools/build-ia64-tools.sh` builds Ski and the GNU binutils into
one directory:

    linux/tools/build-ia64-tools.sh ia64-tools
    export PATH=$PWD/ia64-tools/bin:$PATH
    bski -noconsole ./hello

Give `-noconsole`. Without it, Ski opens an xterm for the console when
the host has one.

The script applies `linux/tools/ski.patch` to Ski. The patch:

- Sets the floating-point status register (`ar.fpsr`) to the value that
  the Linux kernel gives a new program. Without it, the floating-point
  traps are on and the precision is 24 bits.
- Makes `close` of a file descriptor that is not open give `EBADF`.
- Adds `unlinkat`, which `std::filesystem::remove_all` uses, and makes
  `openat` with a directory descriptor use the descriptor of the host.

Ski does not have the `statx` system call. It writes
`doSyscall: unimplemented system call ???(1350)` when a program calls
`stat`. picolibc then uses `newfstatat`, thus the program operates
correctly. A program that asks for a very large memory area (for example
`new` with more than the address space) can stop Ski. On Linux, `brk`
gives an error and `new` throws `std::bad_alloc`.

Ski and binutils are GPL programs. The tests use them, but they are not
part of the SDK.

## The tests

`tests/run-tests.sh` builds these programs and runs them in Ski:

- `abitest` at -O0, -O2 and -Os. It checks the arguments, the
  environment, structures, variable arguments, 64-bit division,
  `long double`, constructors and destructors, `setjmp`, `malloc` and
  files.
- `hello`, and a program that exits with status 3.
- `cxx26test` (`examples/cxx26test.cpp`) at -O0 and -O2, the C++26 test
  of the SDKs. Refer to [C++](cxx.md).
- `ia64cxx` (`linux/examples/ia64cxx.cpp`) at -O0, -O1, -O2 and -Os. It
  checks C++ code that had errors on IA-64: exceptions after an early
  return, rethrow, arguments of classes that are not trivial, loops that
  the software pipeliner changes, a failed `new[]` and `long double`.
  Set `CXXTEST=no` to skip the C++ tests.
- `ldtest` at -O0 and -O2. It prints the bits of `long double` and
  `double` divisions, conversions and a value kept across `longjmp`. The
  host's `cc` builds `ldtest` too. The output of the two must be the
  same, because x86 has the same 80-bit `long double`. `ldtest` does not
  print the sign of a NaN: the default NaN of x86 is negative and the
  default NaN of IA-64 is positive.

Do the tests:

    CC=.../bin/clang SYSROOT=.../sysroot linux/tests/run-tests.sh
