# Using the BSD SDK

## The targets

Each target has its own sysroot. Give the CPU flags of the table to
clang when you compile your program: the library uses the same flags.

| Target | CPU flags | CPU | `long`, pointers |
|---|---|---|---|
| `i386-unknown-freebsd` | `-march=i486` | i486 and later, x87 | 32 bits |
| `i386-unknown-netbsd` | `-march=i486` | i486 and later, x87 | 32 bits |
| `i386-unknown-openbsd` | `-march=i486` | i486 and later, x87 | 32 bits |
| `x86_64-unknown-freebsd` | | x86-64 | 64 bits |
| `x86_64-unknown-netbsd` | | x86-64 | 64 bits |
| `x86_64-unknown-openbsd` | | x86-64 | 64 bits |
| `powerpc-unknown-freebsd` | | 32-bit PowerPC (G3, G4) | 32 bits |
| `powerpc-unknown-netbsd` | | 32-bit PowerPC | 32 bits |
| `powerpc-unknown-openbsd` | | 32-bit PowerPC | 32 bits |
| `m68k-unknown-netbsd` | `-m68020 -mcmodel=large` | 68020 and later | 32 bits |
| `sparc-unknown-netbsd` | `-mcpu=v8` | SPARC V8 | 32 bits |
| `sparc-unknown-openbsd` | `-mcpu=v8` | SPARC V8 | 32 bits |
| `mips-unknown-netbsd` | `-march=mips1 -mllvm -enable-shrink-wrap=false` | MIPS I and later, big endian | 32 bits |
| `mipsel-unknown-netbsd` | `-march=mips1 -mllvm -enable-shrink-wrap=false` | MIPS I and later, little endian | 32 bits |

On 32-bit x86, you can also leave out `-march`. Then clang builds for
the Pentium 4 on FreeBSD, the i486 on NetBSD and the Pentium on OpenBSD.
The i486 library links with all of them.

Notes on the CPUs:

- 32-bit x86: `long double` is the x87's 80-bit format, as on the BSDs.
- 68k: the code does not use the 68881 FPU. The large code model is
  necessary, because the small model reaches only 32 KB. `long double`
  is the same as `double`. NetBSD's own `long double` has 96 bits, thus
  do not give a `long double` to code that NetBSD's compiler built.
- SPARC: `long double` is the same as `double`, as on NetBSD/sparc and
  OpenBSD/sparc.
- MIPS: the code uses the o32 ABI and is not position-independent.
  `-mllvm -enable-shrink-wrap=false` prevents a crash of clang on some
  MIPS I code. The code uses the FPU. NetBSD emulates the FPU on CPUs
  that do not have one.
- PowerPC on FreeBSD: FreeBSD 12.0 changed `time_t` from 32 bits to 64
  bits. At startup the C library reads the release from the kernel
  (`sysctl kern.osreldate`) and uses the `struct stat` and
  `struct timeval` of that release.
- x86-64 on OpenBSD: clang adds `endbr64` instructions
  (`-fcf-protection=branch`), as OpenBSD's compiler does.

## The sysroot

Build the sysroot (a minute or two) anywhere, and give it to clang with
`--sysroot`:

    TARGET=x86_64-unknown-netbsd BIN=.../bin LLVM_SRC=.../llvm \
      PICOLIBC_SRC=.../picolibc bsd/build-sysroot.sh .../x86_64-unknown-netbsd

| Variable | Default | Meaning |
|---|---|---|
| `TARGET` | `i386-unknown-$BSD` | the target, from the table above |
| `BSD` | `freebsd` | `freebsd`, `netbsd` or `openbsd`, if `TARGET` is not set |
| `BIN` | | the toolchain's `bin/` directory: clang and the LLVM tools, with the back end of the CPU |
| `LLVM_SRC` | | a clang-retro/llvm checkout, for compiler-rt |
| `PICOLIBC_SRC` | | a clang-retro/picolibc checkout |
| `WORK` | `./build-$TARGET` | the build directory |

The script needs meson, ninja and cmake 3.31 or later. Then build your
program:

    clang --target=i386-unknown-freebsd -march=i486 \
      --sysroot=.../i386-unknown-freebsd -static -O2 hello.c -o hello
    clang --target=x86_64-unknown-netbsd -fuse-ld=lld \
      --sysroot=.../x86_64-unknown-netbsd -static -O2 hello.c -o hello
    clang --target=m68k-unknown-netbsd -m68020 -mcmodel=large -fuse-ld=lld \
      --sysroot=.../m68k-unknown-netbsd -static -O2 hello.c -o hello
    clang --target=i386-unknown-openbsd -fuse-ld=lld \
      --sysroot=.../i386-unknown-openbsd -static -O2 hello.c -o hello
    clang --target=i386-unknown-openbsd -fuse-ld=lld -no-pie \
      --sysroot=.../i386-unknown-openbsd -static -O2 hello.c -o hello

### FreeBSD

clang's FreeBSD driver links with `ld.lld`, as on FreeBSD. It links
`crt1.o`, `libc.a` and `libgcc.a`. `libgcc.a` is compiler-rt's builtins,
as on FreeBSD. The program is a static ELF executable with the FreeBSD
brand in its ELF header. Copy it to a FreeBSD machine and run it.

### NetBSD

The NetBSD driver needs `-fuse-ld=lld`, because it looks for GNU ld
without it. It links `crt0.o` and `libc.a`, which has the builtins in it,
as NetBSD's `libc.a` has. On 68k and MIPS, the driver also links
`libgcc.a`. The sysroot has a `libgcc.a` with the builtins and an empty
`libgcc_eh.a`. The program has the NetBSD ident note.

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
  from the address that the program's `.openbsd.syscalls` section gives
  for that call. The C library makes all of its calls from one address,
  and its section gives that address for each call. lld makes the
  `PT_OPENBSD_SYSCALLS` program header from it.
- clang uses the stack protector by default on OpenBSD. The C library
  has `__guard_local`, which the kernel fills with random bytes, and
  `__stack_smash_handler`.

## What works

- `printf` and the rest of stdio, with floating point and `long double`,
  `malloc`, the string and math functions, `setjmp`, static constructors
  and destructors, `argv`, `environ` and the exit status.
- Files: `open`, `read`, `write`, `lseek`, `close`, `stat`, `fstat`,
  `lstat`, `isatty`, `unlink`, `rename`, `mkdir`, `rmdir`, `chdir`,
  `access`. The BSD error numbers become `errno` values.
- `time`, `gettimeofday`, `getpid`, `kill`, `raise`.
- The UNIX 98 calls: `fork`, `exec`, `waitpid`, `pipe`, signals from the
  kernel (`sigaction`, `sigprocmask`), directories (`opendir`,
  `readdir`), `getcwd`, `termios.h`, `mmap`, `poll`, `select`, System V
  IPC, `uname`, user-mode threads (`pthread.h`, `semaphore.h`) and
  `ucontext.h`. The sysroots supply 709 of the 710 UNIX 98 interfaces.
  Refer to [Completeness](completeness.md).
- The C library selects each system call from the release of the
  kernel. A BSD kernel stops a program that makes a call that the
  kernel does not have. Thus one program operates on the old and the
  new releases.
- 64-bit arithmetic, from the builtins.
- FreeBSD: the C library makes the 4.4BSD system calls, with the old
  `stat` and `lseek`. FreeBSD 12 and 7 and later keep them under
  `COMPAT_FREEBSD11` and `COMPAT_FREEBSD6`, which the GENERIC kernel has.
  A 64-bit FreeBSD runs 32-bit x86 programs too (`COMPAT_FREEBSD32`).
- NetBSD: the old `stat` (`__stat13`) and a 32-bit `gettimeofday`.
  NetBSD 3.0 and 5.0 and later keep them under `COMPAT_30` and
  `COMPAT_50`, which the GENERIC kernels have.
- OpenBSD 3.4 to 8.0 on 32-bit x86. Refer to [Running BSD programs](bsd-running.md)
  for the releases that the tests use.

## Not there yet

- Sockets are not in the C library yet.
- Threads are in user mode. All threads use one kernel thread. A thread
  that waits in a system call (for example `read`) stops all threads.
- `getmsg`, `putmsg` and the other STREAMS calls return `ENOSYS`.
- `waitid` with `WNOWAIT` returns `EINVAL`.
- `statvfs` returns `ENOSYS` on FreeBSD before 5.0, NetBSD before 3.0
  and OpenBSD before 5.5.
- `dlopen` always fails, because the programs are static.
- FreeBSD 2.x, NetBSD 1.4 and earlier, and OpenBSD 3.3 and earlier used
  a.out on 32-bit x86, not ELF. These releases are not supported. On the
  other CPUs, only the ELF releases of each BSD are supported.
- OpenBSD on 68k (mvme68k, mac68k) and on MIPS: clang has no OpenBSD
  target for these CPUs yet.
- 64-bit MIPS (n32 and 64), 64-bit SPARC and 64-bit PowerPC are not done yet.
- A `-current` OpenBSD snapshot between two releases can have new
  system call numbers before its `kern.osrevision` changes.
- Linking against the BSDs' own shared libraries is not done.
- C++: refer to [C++](cxx.md) for the C++ library and its limits.
