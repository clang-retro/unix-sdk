# C++ details

This page tells how the C++ library of the IRIX, Solaris, BSD and Linux
sysroots operates, and what its limits are. For an overview, refer to [C++](cxx.md).

## The files

`tools/build-libcxx.sh` builds libc++, libc++abi and libunwind from
clang-retro/llvm for the sysroot. It puts these files in the sysroot:

| File | Contents |
|---|---|
| `usr/include/c++/v1/` | the libc++ headers |
| `usr/lib/libc++.a` | libc++, with libc++abi and libunwind in it |
| `usr/lib/libc++abi.a` | libc++abi and libunwind |
| `usr/lib/libunwind.a` | libunwind |
| `usr/lib/libc++experimental.a` | the experimental parts of libc++ |
| `usr/lib/libpthread.a` | an empty library: the threads are in `libc.a` |
| `usr/share/zoneinfo/tzdata.zi`, `leap-seconds.list` | the IANA time zone database (public domain) |

For IRIX, each ABI has its library directory (`usr/lib`, `usr/lib32`,
`usr/lib64`). The script reads the symbols of `libc.a` to find what the C
library has. With `pthread_create`, it builds the thread support. With
`clock_gettime`, it builds `steady_clock`. With
`__cxa_thread_atexit_impl`, libc++abi uses it for the destructors of
`thread_local` objects.

## Exceptions

libunwind reads the DWARF unwind tables (`.eh_frame`). A static program
has no dynamic linker that tells libunwind where the tables are. Thus
libunwind reads the ELF header of the program (`__ehdr_start`), finds the
`PT_GNU_EH_FRAME` program header and uses the `.eh_frame_hdr` index. The
linker makes these with `--eh-frame-hdr`. The FreeBSD, NetBSD, OpenBSD and
Solaris drivers always give this option. The IRIX driver gives it when
`clang++` links the program. A C program thus keeps the program headers
of earlier versions.

### Exceptions on Linux (IA-64)

IA-64 does not use `.eh_frame`. Each function has an entry in the unwind
table (`.IA_64.unwind`), and the linker puts the table in a segment of type
`PT_IA_64_UNWIND`. libunwind finds this segment through the ELF header of
the program (`__ehdr_start`). The unwind descriptors give the frame of each
function, and the personality routine and the language-specific data come
after them. libunwind also reads the register stack (`ar.bsp`) of each
frame. For the details, refer to `ia64-exceptions.md` in the clang-retro
documentation.

## Threads

picolibc's UNIX layer has POSIX threads in user mode. The Linux layer
uses the same threads on IA-64. All threads are in
one process and one kernel thread. A thread runs until it blocks on a
mutex, a condition variable or a join, or until it sleeps or yields. A
system call that blocks (for example `read`) stops all threads.

Thus:

- `std::thread`, `std::jthread`, `std::async`, futures, mutexes,
  condition variables, `std::latch`, `std::barrier`, `std::stop_token`
  and atomic waits operate.
- Two threads do not run at the same time. A loop that does not block or
  yield stops the other threads. Use `std::this_thread::yield()` in such a
  loop.

## Thread-local variables

On Linux (IA-64), `thread_local` variables use the thread pointer (`r13`),
as GCC and glibc do. The start code of picolibc makes the TLS block of the
main thread. `pthread_create` makes a TLS block for each new thread, and
the thread switch changes `r13`. The destructors of `thread_local` objects
use `__cxa_thread_atexit_impl` of picolibc, as on the other systems.
Atomic waits use a timed backoff, not the `futex` system call: a `futex`
wait would stop all of the threads.

On IRIX, Solaris and the BSDs:

These systems have no thread pointer for programs, or not on all of their
releases. The clang driver thus compiles `thread_local` variables as
emulated TLS. Each access calls `__emutls_get_address` in picolibc. This
function gives each thread its own copy of the variable at its first
access. It frees the copies when the thread ends.

The driver selects emulated TLS for:

- IRIX, at all times.
- FreeBSD, NetBSD and Solaris, when the sysroot has picolibc
  (`usr/include/picolibc.h`).
- FreeBSD before 5, NetBSD before 6 and Solaris before 9, when the target
  has the release (for example `i386-unknown-freebsd4.11`).

`-fno-emulated-tls` stops this. Do not use it with these sysroots.

picolibc registers the destructors of `thread_local` objects
(`__cxa_thread_atexit_impl`). They run when the thread ends, before the
destructors of the thread keys. For the main thread, they run when the
program ends.

## Atomic operations

Some CPUs cannot do all atomic operations in one instruction:

- The i386 and i486 have no 64-bit compare-and-swap.
- SPARC V8 has no compare-and-swap.

clang calls `__atomic_*` functions for these operations. picolibc has
them (`libos/unix/unix-atomic.c`). The threads are cooperative, thus a
plain operation is atomic. Do not use these operations on a value that a
signal handler also changes.

## Files and directories

`<filesystem>` uses the calls of the C library: `opendir`, `stat`,
`mkdir`, `rename`, `remove` and the others. The C library has no `openat`
or `unlinkat`. Thus `remove_all` reads each directory with a
`directory_iterator`. Another program that changes the directory at the
same time can make `remove_all` fail.

## Random numbers

On the BSDs, `std::random_device` calls `arc4random`. picolibc seeds
`arc4random` with `getentropy`, which reads `/dev/urandom`, or
`/dev/random` if there is no `/dev/urandom`. On IRIX and Solaris,
`std::random_device` reads `/dev/urandom`. If that device does not open,
`std::random_device` throws `std::system_error`. Solaris before 8 and IRIX
have no `/dev/urandom` unless you install a driver for it.

## Time zones

`std::chrono::tzdb`, `locate_zone`, `zoned_time` and `current_zone` are
in `libc++experimental.a`. Compile and link with `-fexperimental-library`.
libc++ reads the IANA database from the text file `tzdata.zi`. These
systems keep their own zoneinfo files in the compiled format, which
libc++ does not read. Thus the sysroot has `tzdata.zi` and
`leap-seconds.list` in `usr/share/zoneinfo`, from the tzdata of the
build host (`TZDATA` of `build-libcxx.sh` names another directory).

Copy the two files to the target system. libc++ reads them from the
directory that the environment variable `TZDIR` names, or else from
`/usr/share/zoneinfo`. `current_zone()` uses the zone name in `TZ` (for
example `EST5EDT` or `Europe/Paris`), or else the target of the symbolic
link `/etc/localtime`.

## Locales

The C library is built with multibyte support (`mb-capable`). The
`"C.UTF-8"` locale converts between UTF-8 and wide characters:
`std::locale("C.UTF-8")` and its `codecvt` facet operate. There are no
locales for languages or countries.

## Limits

- Locales: only `"C"` and `"C.UTF-8"`.
- Shared libraries: the library is static only.
- Linux (IA-64): `std::format` and `std::to_chars` write a `long double`
  with the precision of `double`, as libc++ does on all targets where
  `long double` is not `double`. `printf` writes all of the 64 bits of
  the 80-bit format.
