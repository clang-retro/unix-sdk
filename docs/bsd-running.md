# Running BSD programs

The tests run the programs in two ways:

- bsdrun runs 32-bit x86 programs on Linux, without a BSD system.
- `tools/bsd-vm.py` and `tools/openbsd-vm.py` boot the installer of a
  real BSD release in QEMU and run the programs on its kernel.

## What the tests run on

| Target | Where the tests run |
|---|---|
| `i386-unknown-freebsd` | bsdrun |
| `i386-unknown-netbsd` | bsdrun |
| `i386-unknown-openbsd` | bsdrun, and the kernels of OpenBSD 3.4 to 8.0 in QEMU |
| `x86_64-unknown-freebsd` | FreeBSD 14.4 in QEMU |
| `x86_64-unknown-netbsd` | NetBSD 10.1 in QEMU |
| `m68k-unknown-netbsd` | NetBSD 11.0 (virt68k) in QEMU |
| `mipsel-unknown-netbsd` | NetBSD 10.1 (evbmips, Malta) in QEMU |
| the other targets | build only |

QEMU cannot boot the other targets yet:

- NetBSD on the big-endian Malta board stops at the PCI bus in QEMU.
- The installers of the PowerPC (Macintosh) and SPARC ports do not boot
  to a shell on QEMU's machines with the scripts yet.

## bsdrun

bsdrun runs static 32-bit FreeBSD, NetBSD and OpenBSD programs on an x86
Linux machine. It identifies the BSD from the ELF brand (FreeBSD or
OpenBSD) or the NetBSD note. Linux loads the program itself, because a
static i386 ELF program needs nothing from the OS to load. bsdrun
follows the program with `ptrace`. At each system call, it puts the
Linux call that does the same work in the registers. Then it gives the
result back the BSD way, with the carry flag, BSD error numbers and BSD
structures. bsdrun needs a Linux host that runs 32-bit programs (most
x86-64 hosts do) and that allows `ptrace`.

    cc -O2 -o bsdrun bsd/tools/bsdrun.c
    ./bsdrun ./hello
    ./bsdrun -v ./hello          # print each system call
    ./bsdrun -r 200311 ./hello   # an OpenBSD program, as on OpenBSD 3.4

bsdrun translates only the calls that the C library makes: files,
directories, `stat`, links (`symlink`, `readlink`), `chmod`, `fchmod`,
`truncate`, `ftruncate`, time, `mmap` and the heap. Other calls, for
example `statfs`, fail with `ENOSYS`. When an OpenBSD program asks for the release, bsdrun
gives 8.0, or the `kern.osrevision` value of `-r` (200311 for 3.4, 200411
for 3.6, 201405 for 5.5, 201605 for 5.9, 202204 for 7.1). It gives the
program the calls and structures of that release. For a static PIE,
bsdrun grows the heap itself, because Linux puts the `brk` area away
from such a program.

`tests/run-tests.sh` builds `abitest` at -O0, -O2 and -Os, `hello` and a
program that exits with status 3 for the i486, and `abitest` for the
Pentium 4. Then it runs them in bsdrun, which it builds with the host's
`cc`:

    CC=.../bin/clang SYSROOT=.../i386-unknown-freebsd bsd/tests/run-tests.sh
    BSD=netbsd CC=.../bin/clang SYSROOT=.../i386-unknown-netbsd bsd/tests/run-tests.sh
    BSD=openbsd CC=.../bin/clang SYSROOT=.../i386-unknown-openbsd bsd/tests/run-tests.sh

For OpenBSD, the tests also build `-no-pie` programs, and run `abitest`
as each release that changed the system calls.

## Real kernels in QEMU

The BSDs are free software, thus anybody can download their installers
and pass them on. `tools/bsd-vm.py` boots the installer of a BSD in QEMU
with a serial console, and goes to the installer's shell. It sends each
program to the guest over the serial line, and runs the programs in
`/tmp`. It needs only QEMU and the installer: no disk image and no file
system tools.

    media=$(bsd/tools/fetch-bsd-media.sh netbsd-mipsel media)
    TARGET=mipsel-unknown-netbsd CC=.../bin/clang \
      SYSROOT=.../mipsel-unknown-netbsd \
      bsd/tests/run-vm.sh tests-out netbsd-mipsel "$media"

`tests/run-vm.sh` builds `abitest` at -O0, -O2 and -Os, `hello`, a
program that exits with status 3 and `posixtest` (the UNIX 98 calls)
for `TARGET`, and examines the console
output of each program. Without the last two arguments, it only builds
the programs.

`tools/fetch-bsd-media.sh` downloads the installer of a system and
prints the argument for `bsd-vm.py`:

| System | Installer | QEMU |
|---|---|---|
| `freebsd-x86_64` | FreeBSD 14.4 amd64 bootonly CD | `qemu-system-x86_64` |
| `netbsd-x86_64` | NetBSD 10.1 amd64 `boot-com.iso` | `qemu-system-x86_64` |
| `netbsd-m68k` | NetBSD 11.0 virt68k kernel and RAM disk | `qemu-system-m68k -M virt` |
| `netbsd-mipsel` | NetBSD 10.1 evbmips-mipsel `netbsd-INSTALL_MALTA` | `qemu-system-mipsel -M malta` |

How `bsd-vm.py` works:

- FreeBSD: the loader of the CD uses the PC screen. The script changes
  `loader.conf` in a copy of the CD image, so that the loader and the
  kernel use the serial line. The new file has the same length as the
  old file, thus the CD stays bootable.
- NetBSD on Malta: QEMU does not set the PCI interrupt routing that the
  board's firmware sets. The USB controller and the network card stop
  the kernel. The script disables the USB controller in the kernel's
  configuration at boot (`boot -c`) and gives QEMU no network card.
- The script sends each file gzip-compressed, as `printf` commands of
  the shell. It sends four lines, then waits for the guest to tell that
  it has done them. The serial line has no flow control, thus a full
  input queue in the guest loses bytes. `gunzip` in the guest checks
  each file.
- The script uses KVM for x86-64 guests if the host has `/dev/kvm`.
  Other guests use QEMU's emulation, which is slower: a test run takes
  10 to 30 minutes.

Set `BSD_VM_VERBOSE=1` to see all of the console, and `BSD_VM_TIMEOUT`
(seconds, default 1800) to change the time limit.

### OpenBSD on 32-bit x86

`tests/run-openbsd-vm.sh` boots the installer kernel (`bsd.rd`) of each
OpenBSD/i386 install CD in `qemu-system-i386` and runs the tests there:
`abitest` at -O0, -O2 and -Os, `abitest` for the Pentium, `hello`, the
exit status and `posixtest`. It builds each program as a static PIE (for 5.7 and
later) and with `-no-pie`. It needs `qemu-system-i386`, `xorriso` and
`mkfs.fat`, and uses KVM if it can.

    cds=$(bsd/tools/fetch-openbsd-cd.sh cds 3.4 5.5 8.0)
    CC=.../bin/clang SYSROOT=.../i386-unknown-openbsd \
      bsd/tests/run-openbsd-vm.sh tests-out $cds

`tools/openbsd-vm.py` does the work for one CD. The boot loader uses the
PC screen and keyboard. The script reads the screen through the QEMU
monitor and types `set tty com0`, so that the kernel and the installer
use the serial line. Then it selects the installer's shell, mounts the
programs (on a second CD) on `/mnt` and an empty MS-DOS disk on `/tmp`,
and runs `/mnt/run.sh` in `/tmp`.

The tests passed on the kernels of OpenBSD 3.4, 3.5, 3.6, 4.0, 4.5, 5.0,
5.2 to 5.9, 6.0, 6.5, 6.6, 6.7, 7.0, 7.1, 7.3, 7.4, 7.5, 7.9 and 8.0. The
CI runs the releases that changed the system calls or what a static
program needs: 3.4, 3.6, 5.5, 5.7, 5.9, 6.7, 7.1, 7.5 and 8.0.
