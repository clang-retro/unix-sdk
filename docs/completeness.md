# Completeness

This page tells how much of the UNIX programming interface each sysroot
supplies. It also tells how to measure the value again.

## Results

| System | Sysroot | Interfaces | Headers | Completeness |
|---|---|---:|---:|---:|
| IRIX 5.3 and 6.x | picolibc with its IRIX layer | 709 of 710 | 71 of 72 | **99%** |
| Solaris 2.5 to 11.4 | picolibc with its Solaris layer | 709 of 710 | 71 of 72 | **99%** |
| FreeBSD, NetBSD and OpenBSD | picolibc with its BSD layer | 369 of 710 | 49 of 72 | **51%** |
| Haiku R1 | Haiku's own packages | 626 of 710 | 58 of 72 | **88%** |

The completeness value is the percentage of the interfaces that are
present. The headers are for information only.

The IRIX and Solaris values are the same. The two layers of picolibc
use the same System V Release 4 code (`libos/unix`), and the remainder
of the C library is the same code. The BSD layer does not use
`libos/unix` yet. Thus its value is lower.

The Haiku sysroot contains the headers and libraries of Haiku itself.
Thus 88% is the UNIX 98 coverage of Haiku, not a gap in this SDK.

Date of measurement: 2 December 2026 (IRIX and Solaris), 1 December
2026 (the BSDs and Haiku). The tools were:

- clang from the `llvm-prebuilt` release of clang-retro/llvm, commit
  `2246ac1e1e3a`.
- clang-retro/picolibc, commit `a2443ec` (the BSDs) and pull request
  #60 (IRIX and Solaris).
- Haiku packages `haiku-r1~beta6_hrev60523-1` and `gcc-15.3.0_2026_10_11-2`
  (x86_64).

## The reference

The reference is the Single UNIX Specification, Version 2 (UNIX 98),
System Interfaces and Headers (XSH), Issue 5. The Open Group publishes
it at <https://pubs.opengroup.org/onlinepubs/7908799/>.

We use UNIX 98 because the vendor systems use it:

- IRIX 6.5 and Solaris 7 and later have UNIX 98 brands.
- The BSDs and Haiku implement most of it.
- One reference for all systems lets you compare the values.

The reference list is in
[`tools/completeness/unix98-xsh.txt`](../tools/completeness/unix98-xsh.txt).
It has:

- 710 interfaces: functions, external variables and macros. Each
  interface has the headers that its SYNOPSIS section includes.
- 72 headers.

The list does not include the overview pages of the index (for example
"Threads") and the `exec` family page. The family members (`execl` to
`execvp`) are in the list.

Two interfaces have an error in UNIX 98. For these, the list uses the
header from POSIX.1-2001 (Issue 6):

- `wcrtomb` uses `<wchar.h>`, not `<stdio.h>`.
- `optarg` uses `<unistd.h>`, not `<stdio.h>`.

To make the list again, run
[`tools/completeness/fetch-unix98.py`](../tools/completeness/fetch-unix98.py).
It reads the index page and the page of each interface.

## The method

The test is a compile and link test. A declaration alone is not
sufficient. A function that is in the library but not in a header is
not sufficient.

For each interface, the tool
[`tools/completeness/measure.py`](../tools/completeness/measure.py)
does these steps:

1. It writes a C program. The program defines `_XOPEN_SOURCE` as 500.
   Then it includes the headers of the interface.
2. If the headers do not define the interface as a macro, the program
   puts the address of the interface in a `volatile` variable. This
   makes the linker find the interface in the libraries.
3. It compiles and links the program with the compiler and the sysroot.
4. The interface is present if the compiler and the linker do not
   show an error.

For each header, the tool compiles and links a program that includes
only that header. The header is present if this is successful.

The tool does not run the programs. Thus the test does not show if an
interface operates correctly. The tests in each system directory do
this for a smaller set of interfaces.

The tool puts each interface in the group of the last header of its
SYNOPSIS. The table in [Results by header](#results-by-header) uses
these groups.

## Measure a sysroot

1. Make the sysroot with the `build-sysroot.sh` script of the system.
   Refer to the page of the system.
2. Run the tool with the compiler command for the system:

        python3 -I tools/completeness/measure.py \
          --cc "clang --target=mips64-sgi-irix6.5 -mabi=n32 --sysroot=SYSROOT -static"

The compiler commands that we used are:

| System | Compiler command |
|---|---|
| IRIX | `clang --target=mips64-sgi-irix6.5 -mabi=n32 --sysroot=SYSROOT -static` |
| Solaris (SPARC) | `clang --target=sparc-sun-solaris -mcpu=v8 --sysroot=SYSROOT -static` |
| Solaris (x86) | `clang --target=i386-pc-solaris -march=i486 --sysroot=SYSROOT -static` |
| FreeBSD | `clang --target=i386-unknown-freebsd -march=i486 --sysroot=SYSROOT -fuse-ld=lld -static` |
| NetBSD | `clang --target=i386-unknown-netbsd -march=i486 --sysroot=SYSROOT -fuse-ld=lld -static` |
| OpenBSD | `clang --target=i386-unknown-openbsd -march=i486 --sysroot=SYSROOT -fuse-ld=lld -static` |
| Haiku | `clang --target=x86_64-unknown-haiku --sysroot=SYSROOT -fuse-ld=lld` |

The tool has these options:

- `--missing` writes the names of the missing interfaces and headers.
- `--markdown` writes the table of results by header.
- `--jobs N` sets the number of compilers that operate at the same time.

The values for the other CPUs and ABIs of a system are the same, because
the library source is the same. We measured these:

- IRIX: n32.
- Solaris: SPARC and x86. The two values are the same.
- The BSDs: 32-bit x86.
- Haiku: x86_64.

When you change the C library or the sysroot, measure again. Then
update this page and the value in the README file.

## What is missing

The IRIX and Solaris sysroots do not have these parts of UNIX 98:

- `varargs.h`. The clang resource directory has a `varargs.h` that
  stops the compilation with an error. Thus a sysroot cannot supply it.
  Use `stdarg.h`.
- The `regexp` entry of the `regexp.h` group. This is the name of the
  manual page, not an interface. The tool counts it as missing.

Some interfaces are present but operate in a limited mode. Refer to
the "Not there yet" sections of the IRIX and Solaris pages.

The BSD sysroots do not have these parts of UNIX 98:

- Processes: `fork`, `exec`, `wait`, `pipe`, `dup`.
- Users and groups: `getuid`, `setuid` and the related calls.
- Signals: `sigaction` and the related calls. Only `signal` and `raise`
  operate.
- Directories: `opendir`, `readdir` and the related calls. `getcwd`.
- Terminals: `termios.h`.
- Threads: `pthread.h`, `semaphore.h`, `sched.h`.
- Memory: `mmap` and the related calls.
- IPC: message queues, semaphores and shared memory.
- Other: `uname`, `poll`, `select`, `syslog`, `dlopen`, `ucontext.h`.

Haiku does not have these parts of UNIX 98:

- `aio.h`, `mqueue.h`, `ndbm.h`, `iconv.h`, `stropts.h`, `ucontext.h`,
  `sys/shm.h`.
- Some scheduler calls and some `pthread_attr` calls.
- Some legacy interfaces, for example `regexp.h`, `re_comp.h` and
  `gamma`.

## Results by header

The columns show the number of interfaces in the group, and the number
that each sysroot supplies.

| Header | Interfaces | IRIX, Solaris | BSDs | Haiku |
|---|---:|---:|---:|---:|
| (no header: `environ`) | 1 | 1 | 1 | 1 |
| `aio.h` | 8 | 8 | 0 | 0 |
| `assert.h` | 1 | 1 | 1 | 1 |
| `ctype.h` | 17 | 17 | 17 | 17 |
| `dirent.h` | 6 | 6 | 0 | 6 |
| `dlfcn.h` | 4 | 4 | 0 | 4 |
| `errno.h` | 1 | 1 | 1 | 1 |
| `fcntl.h` | 3 | 3 | 2 | 3 |
| `fmtmsg.h` | 1 | 1 | 0 | 0 |
| `fnmatch.h` | 1 | 1 | 1 | 1 |
| `ftw.h` | 2 | 2 | 0 | 2 |
| `glob.h` | 2 | 2 | 0 | 2 |
| `grp.h` | 5 | 5 | 5 | 5 |
| `iconv.h` | 3 | 3 | 3 | 0 |
| `langinfo.h` | 1 | 1 | 1 | 1 |
| `libgen.h` | 4 | 4 | 2 | 2 |
| `locale.h` | 2 | 2 | 2 | 2 |
| `math.h` | 45 | 45 | 45 | 44 |
| `monetary.h` | 1 | 1 | 1 | 1 |
| `mqueue.h` | 8 | 8 | 0 | 0 |
| `ndbm.h` | 9 | 9 | 9 | 0 |
| `nl_types.h` | 3 | 3 | 0 | 3 |
| `poll.h` | 1 | 1 | 0 | 1 |
| `pthread.h` | 77 | 77 | 0 | 71 |
| `pwd.h` | 5 | 5 | 5 | 5 |
| `re_comp.h` | 2 | 2 | 0 | 0 |
| `regex.h` | 4 | 4 | 4 | 4 |
| `regexp.h` | 6 | 5 | 0 | 0 |
| `sched.h` | 8 | 8 | 0 | 3 |
| `search.h` | 11 | 11 | 7 | 11 |
| `semaphore.h` | 9 | 9 | 0 | 9 |
| `setjmp.h` | 6 | 6 | 4 | 6 |
| `signal.h` | 29 | 29 | 9 | 27 |
| `stdarg.h` | 3 | 3 | 3 | 3 |
| `stdio.h` | 64 | 64 | 57 | 62 |
| `stdlib.h` | 57 | 57 | 47 | 55 |
| `string.h` | 24 | 24 | 24 | 24 |
| `strings.h` | 8 | 8 | 8 | 8 |
| `stropts.h` | 8 | 8 | 0 | 0 |
| `sys/ipc.h` | 1 | 1 | 0 | 1 |
| `sys/mman.h` | 10 | 10 | 0 | 8 |
| `sys/msg.h` | 4 | 4 | 0 | 4 |
| `sys/resource.h` | 5 | 5 | 0 | 5 |
| `sys/sem.h` | 3 | 3 | 0 | 3 |
| `sys/shm.h` | 4 | 4 | 0 | 0 |
| `sys/stat.h` | 9 | 9 | 4 | 9 |
| `sys/statvfs.h` | 2 | 2 | 0 | 2 |
| `sys/time.h` | 6 | 6 | 2 | 6 |
| `sys/timeb.h` | 1 | 1 | 0 | 1 |
| `sys/times.h` | 1 | 1 | 0 | 1 |
| `sys/uio.h` | 2 | 2 | 0 | 2 |
| `sys/utsname.h` | 1 | 1 | 0 | 1 |
| `sys/wait.h` | 4 | 4 | 0 | 3 |
| `syslog.h` | 4 | 4 | 0 | 4 |
| `termios.h` | 11 | 11 | 0 | 11 |
| `time.h` | 23 | 23 | 14 | 22 |
| `ucontext.h` | 4 | 4 | 0 | 0 |
| `ulimit.h` | 1 | 1 | 0 | 0 |
| `unistd.h` | 83 | 83 | 19 | 79 |
| `utime.h` | 1 | 1 | 0 | 1 |
| `utmpx.h` | 6 | 6 | 0 | 6 |
| `wchar.h` | 55 | 55 | 54 | 55 |
| `wctype.h` | 17 | 17 | 17 | 17 |
| `wordexp.h` | 2 | 2 | 0 | 0 |
| **Total** | **710** | **709** | **369** | **626** |
