/*
 * SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
 * Copyright (c) 2026 clang-retro contributors
 *
 * bsdrun: run a static 32-bit x86 FreeBSD, NetBSD or OpenBSD program on
 * Linux, for testing.
 *
 *   bsdrun [-v] [-r OSREV] PROGRAM [ARGS...]
 *
 * Linux loads the program itself (it ignores the ELF OS/ABI byte, and a
 * static i386 program has no interpreter), and bsdrun follows it with
 * ptrace. At each system call (int $0x80, the number in eax and the
 * arguments on the stack, as on every BSD for x86) it puts the Linux call
 * that does the same work in the registers. The kernel runs that, in the
 * program, so memory, files and brk are the program's own. On the way out
 * bsdrun gives the result back the BSD way: eax (and edx), with the carry
 * flag set and a BSD error number on failure, and BSD structures (stat)
 * converted in place. The ELF header (OS/ABI FreeBSD or OpenBSD) or a
 * NetBSD ident note says which BSD the program is for.
 *
 * OpenBSD changes system call numbers and structures from release to
 * release, and its programs ask the kernel for its release
 * (kern.osrevision). bsdrun answers with OSREV (-r; default 202610,
 * OpenBSD 8.0) and gives the program the calls of that release, so the
 * tests can try each of them: for example -r 200311 for 3.4, 200411 for
 * 3.6, 201405 for 5.5, 201605 for 5.9 and 202204 for 7.1.
 *
 * Directory reads (getdirentries and getdents, in the entry form of each
 * BSD and release) are made from Linux's getdents64.
 *
 * Only what the C library in the sysroot uses is translated; any other
 * call fails with ENOSYS, and -v prints each call. Needs an x86-64 or i386
 * Linux host that runs 32-bit programs.
 */
#define _GNU_SOURCE
#include <errno.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/personality.h>
#include <sys/ptrace.h>
#include <sys/uio.h>
#include <sys/user.h>
#include <sys/wait.h>
#include <unistd.h>

#if defined(__x86_64__)
#define R_NR(r)  ((r).orig_rax)
#define R_AX(r)  ((r).rax)
#define R_BX(r)  ((r).rbx)
#define R_CX(r)  ((r).rcx)
#define R_DX(r)  ((r).rdx)
#define R_SI(r)  ((r).rsi)
#define R_DI(r)  ((r).rdi)
#define R_BP(r)  ((r).rbp)
#define R_SP(r)  ((r).rsp)
#define R_FL(r)  ((r).eflags)
#define R_IP(r)  ((r).rip)
#elif defined(__i386__)
#define R_NR(r)  ((r).orig_eax)
#define R_AX(r)  ((r).eax)
#define R_BX(r)  ((r).ebx)
#define R_CX(r)  ((r).ecx)
#define R_DX(r)  ((r).edx)
#define R_SI(r)  ((r).esi)
#define R_DI(r)  ((r).edi)
#define R_BP(r)  ((r).ebp)
#define R_SP(r)  ((r).esp)
#define R_FL(r)  ((r).eflags)
#define R_IP(r)  ((r).eip)
#else
#error "bsdrun needs an x86 Linux host"
#endif

/* Linux i386 system call numbers. */
enum {
    L_read = 3, L_write = 4, L_open = 5, L_close = 6, L_unlink = 10,
    L_chdir = 12, L_getpid = 20, L_access = 33, L_kill = 37,
    L_rename = 38, L_mkdir = 39, L_rmdir = 40, L_brk = 45, L_ioctl = 54,
    L_getppid = 64, L_gettimeofday = 78, L_llseek = 140, L_mmap2 = 192,
    L_stat64 = 195, L_lstat64 = 196, L_fstat64 = 197, L_getuid32 = 199,
    L_getdents64 = 220, L_exit_group = 252, L_chmod = 15, L_symlink = 83,
    L_readlink = 85, L_fchmod = 94, L_truncate64 = 193, L_ftruncate64 = 194,
};

/* FreeBSD system call numbers (the 4.4BSD ones, which FreeBSD 3 and later
 * all have, with the old lseek, mmap and stat kept for compatibility). */
enum {
    B_exit = 1, B_read = 3, B_write = 4, B_open = 5, B_close = 6,
    B_unlink = 10, B_chdir = 12, B_break = 17, B_getpid = 20,
    B_getuid = 24, B_access = 33, B_kill = 37, B_getppid = 39,
    B_ioctl = 54, B_gettimeofday = 116, B_rename = 128, B_mkdir = 136,
    B_rmdir = 137, B_stat = 188, B_fstat = 189, B_lstat = 190,
    B_getdirentries = 196, B_mmap = 197, B_lseek = 199, B_chmod = 15,
    B_symlink = 57, B_readlink = 58, B_fchmod = 124,
    B_truncate = 200, B_ftruncate = 201, /* with a pad word */
    F_truncate = 479, F_ftruncate = 480, /* FreeBSD 7 and later */
    F_getdirentries64 = 554, /* FreeBSD 12 and later */
};

enum { X_none, X_break, X_stat, X_lseek, X_sysctl, X_tv64, X_pbreak, X_dents };

static int    verbose;
static pid_t  child;

enum { OS_FREEBSD, OS_NETBSD, OS_OPENBSD };
static int os = OS_FREEBSD;

static uint32_t peek32(uint32_t addr)
{
    errno = 0;
    long w = ptrace(PTRACE_PEEKDATA, child, (void *)(uintptr_t)(addr & ~3u), 0);
    if (addr & 3) {
        long w2 = ptrace(PTRACE_PEEKDATA, child, (void *)(uintptr_t)((addr & ~3u) + 4), 0);
        uint64_t both = (uint32_t)w | ((uint64_t)(uint32_t)w2 << 32);
        return (uint32_t)(both >> ((addr & 3) * 8));
    }
    return (uint32_t)w;
}

/* ptrace words are 8 bytes on an x86-64 host: read and write memory with
 * process_vm calls instead, which take any size. */
static int rmem(uint32_t addr, void *buf, size_t n)
{
    struct iovec l = { buf, n }, r = { (void *)(uintptr_t)addr, n };
    return process_vm_readv(child, &l, 1, &r, 1, 0) == (ssize_t)n ? 0 : -1;
}

static int wmem(uint32_t addr, const void *buf, size_t n)
{
    struct iovec l = { (void *)buf, n }, r = { (void *)(uintptr_t)addr, n };
    if (process_vm_writev(child, &l, 1, &r, 1, 0) == (ssize_t)n)
        return 0;
    /* Read-only pages: fall back to ptrace, a word at a time. */
    for (size_t i = 0; i < n; i += sizeof(long)) {
        long w = ptrace(PTRACE_PEEKDATA, child, (void *)(uintptr_t)(addr + i), 0);
        size_t k = n - i < sizeof(long) ? n - i : sizeof(long);
        memcpy(&w, (const char *)buf + i, k);
        if (ptrace(PTRACE_POKEDATA, child, (void *)(uintptr_t)(addr + i), (void *)w) < 0)
            return -1;
    }
    return 0;
}

/* Linux error numbers to BSD ones. 1 to 34 are the same but for 11. */
static uint32_t bsd_errno(int e)
{
    switch (e) {
    case 11: return 35;  /* EAGAIN */
    case 35: return 11;  /* EDEADLK */
    case 36: return 63;  /* ENAMETOOLONG */
    case 37: return 77;  /* ENOLCK */
    case 38: return 78;  /* ENOSYS */
    case 39: return 66;  /* ENOTEMPTY */
    case 40: return 62;  /* ELOOP */
    case 75: return os == OS_OPENBSD ? 87 : 84; /* EOVERFLOW */
    case 88: return 38;  /* ENOTSOCK */
    case 95: return 45;  /* EOPNOTSUPP */
    case 110: return 60; /* ETIMEDOUT */
    default: return e <= 34 ? (uint32_t)e : 22; /* else EINVAL */
    }
}

/* BSD open flags to Linux ones. */
static uint32_t open_flags(uint32_t f)
{
    uint32_t l = f & 3;          /* O_RDONLY, O_WRONLY, O_RDWR */
    if (f & 0x0004) l |= 04000;  /* O_NONBLOCK */
    if (f & 0x0008) l |= 02000;  /* O_APPEND */
    if (f & 0x0080) l |= 010000; /* O_SYNC (O_FSYNC) */
    if (f & 0x0200) l |= 0100;   /* O_CREAT */
    if (f & 0x0400) l |= 01000;  /* O_TRUNC */
    if (f & 0x0800) l |= 0200;   /* O_EXCL */
    if (f & 0x8000) l |= 0400;   /* O_NOCTTY */
    return l;
}

/* BSD signal numbers to Linux ones, for kill. */
static uint32_t linux_sig(uint32_t s)
{
    static const unsigned char map[32] = {
        0, 1, 2, 3, 4, 5, 6, 0 /* EMT */, 8, 9, 7 /* BUS */, 11, 31 /* SYS */,
        13, 14, 15, 23 /* URG */, 19 /* STOP */, 20 /* TSTP */, 18 /* CONT */,
        17 /* CHLD */, 21, 22, 29 /* IO */, 24, 25, 26, 27, 28 /* WINCH */,
        0 /* INFO */, 10 /* USR1 */, 12 /* USR2 */,
    };
    return s < 32 ? map[s] : 0;
}


/* The OpenBSD release bsdrun pretends to be (kern.osrevision), and its
 * era, as in picolibc's libos/bsd/local-bsd.h:
 *   0: 3.4 and 3.5     stat 188-190, 32-bit time_t
 *   1: 3.6 to 5.4      stat 291-293, a bigger struct stat
 *   2: 5.5 to 5.8      stat 38/53/40, gettimeofday 67, 64-bit time_t
 *   3: 5.9 to 7.0      kill 122
 *   4: 7.1 and later   lseek 166, without the pad word */
static int32_t osrev = 202610;
static int     obsd_era = 4;

/* A position-independent program (ELF type ET_DYN, OpenBSD's default):
 * Linux puts its brk area far from the program, not after the bss as a
 * BSD kernel does, so bsdrun grows the heap itself with mmap from
 * heap_end, the end of the program's last page. */
static int      pie;
static uint32_t heap_end;
static char     exe_path[4096];

/* Find heap_end: the end of the program's mappings in /proc/PID/maps, and
 * of the bss mapping right after them. */
static void find_heap_end(void)
{
    char  name[64], line[4200];
    FILE *f;
    snprintf(name, sizeof name, "/proc/%d/maps", (int)child);
    if (!(f = fopen(name, "r")))
        return;
    while (fgets(line, sizeof line, f)) {
        unsigned long start, end;
        char          path[4096] = "";
        if (sscanf(line, "%lx-%lx %*s %*s %*s %*s %4095s", &start, &end, path) < 2)
            continue;
        if (strcmp(path, exe_path) == 0 || (heap_end && start == heap_end && !path[0]))
            if (end > heap_end)
                heap_end = (uint32_t)end;
    }
    fclose(f);
}

/* Set obsd_era from osrev. */
static void set_era(void)
{
    obsd_era = osrev < 200411 ? 0 : osrev < 201405 ? 1 : osrev < 201605 ? 2 : osrev < 202204 ? 3 : 4;
}

/* OpenBSD's own system call numbers, which bsdrun turns into the FreeBSD
 * ones of the same calls (or the X_ ones below) before translating. */
enum {
    O_sysctl = 202, O_stat55 = 38, O_lstat55 = 40, O_fstat55 = 53,
    O_gettimeofday55 = 67, O_kill59 = 122, O_lseek71 = 166,
    O_stat36 = 291, O_fstat36 = 292, O_lstat36 = 293,
    O_getdents55 = 99, O_getdirentries49 = 312,
    /* Calls with no FreeBSD number of their own here. */
    O_SYSCTL = 10000, O_LSEEK_NOPAD, O_GETTIMEOFDAY64, O_GETDENTS64,
};

/* Turn an OpenBSD call number of the release in obsd_era into a FreeBSD
 * one (B_), or an O_ one in capitals for a call FreeBSD has not got in
 * that form; -1 for a call that release does not have here. */
static long obsd_call(uint32_t n)
{
    switch (n) {
    case B_exit: case B_read: case B_write: case B_open: case B_close:
    case B_unlink: case B_chdir: case B_break: case B_getpid: case B_access:
    case B_ioctl: case B_rename: case B_mkdir: case B_rmdir:
    case B_chmod: case B_symlink: case B_readlink: case B_fchmod:
        return n;
    case B_truncate: case B_ftruncate: return obsd_era < 4 ? n : -1;
    case O_sysctl: return O_SYSCTL;
    case B_kill: return obsd_era < 3 ? B_kill : -1;
    case O_kill59: return obsd_era >= 3 ? B_kill : -1;
    case B_gettimeofday: return obsd_era < 2 ? B_gettimeofday : -1;
    case O_gettimeofday55: return obsd_era >= 2 ? O_GETTIMEOFDAY64 : -1;
    case B_lseek: return obsd_era < 4 ? B_lseek : -1;
    case O_lseek71: return obsd_era >= 4 ? O_LSEEK_NOPAD : -1;
    case B_stat: return obsd_era == 0 ? B_stat : -1;
    case B_fstat: return obsd_era == 0 ? B_fstat : -1;
    case B_lstat: return obsd_era == 0 ? B_lstat : -1;
    case O_stat36: return obsd_era == 1 ? B_stat : -1;
    case O_fstat36: return obsd_era == 1 ? B_fstat : -1;
    case O_lstat36: return obsd_era == 1 ? B_lstat : -1;
    case O_stat55: return obsd_era >= 2 ? B_stat : -1;
    case O_fstat55: return obsd_era >= 2 ? B_fstat : -1;
    case O_lstat55: return obsd_era >= 2 ? B_lstat : -1;
    case B_getdirentries: case O_getdirentries49:
        return obsd_era < 2 ? B_getdirentries : -1;
    case O_getdents55: return obsd_era >= 2 ? O_GETDENTS64 : -1;
    default: return -1;
    }
}

/* NetBSD's __stat13 calls (compat_30 in NetBSD 3.0 and later), and its
 * getdents calls. */
enum { N_stat = 278, N_fstat = 279, N_lstat = 280, N_getdents = 272, N_getdents30 = 390 };

/* The forms of the BSD directory entries, as in picolibc's
 * libos/bsd/bsd-file.c:
 *   0: fileno (32 bits), reclen, type, namlen (8 bits), name
 *   1: fileno (64 bits), offset, reclen, type, pad, namlen (16 bits), pad,
 *      name (FreeBSD 12 and later)
 *   2: fileno (64 bits), reclen, namlen (16 bits), type, name (NetBSD 3.0
 *      and later)
 *   3: fileno (64 bits), offset, reclen, type, namlen (8 bits), pad, name
 *      (OpenBSD 5.5 and later) */
static int dent_form;

/* Linux directory entries (struct linux_dirent64), n bytes at l, to BSD
 * entries of form dent_form at b. Returns the size of the BSD entries.
 * A BSD entry is at most two times the size of the Linux entry, so b
 * must hold 2 * n bytes. */
static size_t dents_to_bsd(const unsigned char *l, size_t n, unsigned char *b)
{
    size_t out = 0;
    for (size_t o = 0; o + 19 < n;) {
        uint64_t ino, off;
        uint16_t lreclen, namlen, reclen;
        memcpy(&ino, l + o, 8);
        memcpy(&off, l + o + 8, 8);
        memcpy(&lreclen, l + o + 16, 2);
        uint8_t     type = l[o + 18];
        const char *name = (const char *)l + o + 19;
        namlen = (uint16_t)strnlen(name, lreclen - 19);
        if (dent_form != 1 && dent_form != 2 && namlen > 255)
            namlen = 255;
        unsigned char *d = b + out;
        size_t         hdr = dent_form == 0 ? 8 : dent_form == 2 ? 13 : 24;
        size_t         align = dent_form == 0 ? 4 : 8;
        reclen = (uint16_t)((hdr + namlen + 1 + align - 1) & ~(align - 1));
        memset(d, 0, reclen);
#define D16(o, v) do { uint16_t v_ = (uint16_t)(v); memcpy(d + (o), &v_, 2); } while (0)
#define D32(o, v) do { uint32_t v_ = (uint32_t)(v); memcpy(d + (o), &v_, 4); } while (0)
#define D64(o, v) do { uint64_t v_ = (uint64_t)(v); memcpy(d + (o), &v_, 8); } while (0)
        switch (dent_form) {
        case 0:
            D32(0, ino); D16(4, reclen); d[6] = type; d[7] = (uint8_t)namlen;
            break;
        case 1:
            D64(0, ino); D64(8, off); D16(16, reclen); d[18] = type; D16(20, namlen);
            break;
        case 2:
            D64(0, ino); D16(8, reclen); D16(10, namlen); d[12] = type;
            break;
        default:
            D64(0, ino); D64(8, off); D16(16, reclen); d[18] = type; d[19] = (uint8_t)namlen;
            break;
        }
#undef D16
#undef D32
#undef D64
        memcpy(d + hdr, name, namlen);
        out += reclen;
        o += lreclen ? lreclen : n;
    }
    return out;
}

/* Size of the BSD struct stat, which the Linux struct stat64 (96 bytes)
 * is written into first. */
#define BSD_STAT_SIZE                                                        \
    (os == OS_NETBSD ? 100                                                   \
     : os == OS_OPENBSD && obsd_era == 1 ? 112                               \
     : os == OS_OPENBSD && obsd_era >= 2 ? 108 : 96)

/* Linux struct stat64 (i386) to the BSD's struct stat, in place. */
static void stat_to_bsd(unsigned char *b)
{
    unsigned char l[96];
    memcpy(l, b, 96);
    memset(b, 0, BSD_STAT_SIZE);
#define G32(o) (*(uint32_t *)(l + (o)))
#define G64(o) (*(uint64_t *)(l + (o)))
#define P32(o, v) (*(uint32_t *)(b + (o)) = (uint32_t)(v))
#define P16(o, v) (*(uint16_t *)(b + (o)) = (uint16_t)(v))
#define P64(o, v) (*(uint64_t *)(b + (o)) = (uint64_t)(v))
    if (os == OS_OPENBSD && obsd_era == 1) {
        /* OpenBSD 3.6 to 5.4: 32-bit mode and nlink, a spare word after
         * st_rdev, and the birth time after st_gen. */
        P32(0, G64(0));             /* st_dev */
        P32(4, G64(88));            /* st_ino */
        P32(8, G32(16));            /* st_mode */
        P32(12, G32(20));           /* st_nlink */
        P32(16, G32(24));           /* st_uid */
        P32(20, G32(28));           /* st_gid */
        P32(24, G64(32));           /* st_rdev */
        P32(32, G32(64)); P32(36, G32(68)); /* st_atim */
        P32(40, G32(72)); P32(44, G32(76)); /* st_mtim */
        P32(48, G32(80)); P32(52, G32(84)); /* st_ctim */
        P64(56, G64(44));           /* st_size */
        P64(64, G64(56));           /* st_blocks */
        P32(72, G32(52));           /* st_blksize */
        return;
    }
    if (os == OS_OPENBSD && obsd_era >= 2) {
        /* OpenBSD 5.5 and later: st_mode first, a 64-bit st_ino, and
         * times with a 64-bit time_t (12 bytes each). */
        P32(0, G32(16));            /* st_mode */
        P32(4, G64(0));             /* st_dev */
        P64(8, G64(88));            /* st_ino */
        P32(16, G32(20));           /* st_nlink */
        P32(20, G32(24));           /* st_uid */
        P32(24, G32(28));           /* st_gid */
        P32(28, G64(32));           /* st_rdev */
        P64(32, (int64_t)(int32_t)G32(64)); P32(40, G32(68)); /* st_atim */
        P64(44, (int64_t)(int32_t)G32(72)); P32(52, G32(76)); /* st_mtim */
        P64(56, (int64_t)(int32_t)G32(80)); P32(64, G32(84)); /* st_ctim */
        P64(68, G64(44));           /* st_size */
        P64(76, G64(56));           /* st_blocks */
        P32(84, G32(52));           /* st_blksize */
        return;
    }
    if (os == OS_NETBSD) {
        /* 32-bit mode and nlink, then everything 4 bytes on. */
        P32(0, G64(0));             /* st_dev */
        P32(4, G64(88));            /* st_ino */
        P32(8, G32(16));            /* st_mode */
        P32(12, G32(20));           /* st_nlink */
        P32(16, G32(24));           /* st_uid */
        P32(20, G32(28));           /* st_gid */
        P32(24, G64(32));           /* st_rdev */
        P32(28, G32(64)); P32(32, G32(68)); /* st_atimespec */
        P32(36, G32(72)); P32(40, G32(76)); /* st_mtimespec */
        P32(44, G32(80)); P32(48, G32(84)); /* st_ctimespec */
        P64(52, G64(44));           /* st_size */
        P64(60, G64(56));           /* st_blocks */
        P32(68, G32(52));           /* st_blksize */
        return;
    }
    P32(0, G64(0));                 /* st_dev */
    P32(4, G64(88));                /* st_ino */
    P16(8, G32(16));                /* st_mode */
    P16(10, G32(20));               /* st_nlink */
    P32(12, G32(24));               /* st_uid */
    P32(16, G32(28));               /* st_gid */
    P32(20, G64(32));               /* st_rdev */
    P32(24, G32(64)); P32(28, G32(68)); /* st_atimespec */
    P32(32, G32(72)); P32(36, G32(76)); /* st_mtimespec */
    P32(40, G32(80)); P32(44, G32(84)); /* st_ctimespec */
    P64(48, G64(44));               /* st_size */
    P64(56, G64(56));               /* st_blocks */
    P32(64, G32(52));               /* st_blksize */
}

/* FreeBSD and OpenBSD programs say so in the ELF header; NetBSD ones
 * have a .note.netbsd.ident note. */
static int detect_os(const char *path)
{
    unsigned char buf[65536];
    FILE         *f = fopen(path, "rb");
    if (!f)
        return OS_FREEBSD;
    size_t n = fread(buf, 1, sizeof buf, f);
    fclose(f);
    if (n < 52 || memcmp(buf, "\177ELF", 4) != 0)
        return OS_FREEBSD;
    pie = *(uint16_t *)(buf + 16) == 3; /* ET_DYN */
    if (buf[7] == 9) /* ELFOSABI_FREEBSD */
        return OS_FREEBSD;
    if (buf[7] == 12) /* ELFOSABI_OPENBSD */
        return OS_OPENBSD;
    uint32_t phoff = *(uint32_t *)(buf + 28);
    uint16_t phentsize = *(uint16_t *)(buf + 42), phnum = *(uint16_t *)(buf + 44);
    for (unsigned i = 0; i < phnum; i++) {
        size_t ph = phoff + (size_t)i * phentsize;
        if (ph + 32 > n || *(uint32_t *)(buf + ph) != 4) /* PT_NOTE */
            continue;
        uint32_t off = *(uint32_t *)(buf + ph + 4), sz = *(uint32_t *)(buf + ph + 16);
        for (uint32_t o = off; o + 12 <= off + sz && o + 12 <= n;) {
            uint32_t namesz = *(uint32_t *)(buf + o), descsz = *(uint32_t *)(buf + o + 4);
            if (namesz == 7 && o + 19 <= n && memcmp(buf + o + 12, "NetBSD", 7) == 0)
                return OS_NETBSD;
            if (namesz == 8 && o + 20 <= n && memcmp(buf + o + 12, "OpenBSD", 8) == 0)
                return OS_OPENBSD;
            o += 12 + ((namesz + 3) & ~3u) + ((descsz + 3) & ~3u);
        }
    }
    return OS_FREEBSD;
}

int main(int argc, char **argv)
{
    int a = 1;
    for (;;) {
        if (a < argc && strcmp(argv[a], "-v") == 0) {
            verbose = 1;
            a++;
        } else if (a + 1 < argc && strcmp(argv[a], "-r") == 0) {
            osrev = (int32_t)strtol(argv[a + 1], NULL, 10);
            a += 2;
        } else {
            break;
        }
    }
    if (a >= argc) {
        fprintf(stderr, "usage: bsdrun [-v] [-r OSREV] PROGRAM [ARGS...]\n");
        return 2;
    }
    set_era();

    os = detect_os(argv[a]);
    if (!realpath(argv[a], exe_path))
        snprintf(exe_path, sizeof exe_path, "%s", argv[a]);
    if (verbose)
        fprintf(stderr, "bsdrun: a %s program\n",
                os == OS_NETBSD ? "NetBSD" : os == OS_OPENBSD ? "OpenBSD" : "FreeBSD");
    child = fork();
    if (child < 0) {
        perror("fork");
        return 2;
    }
    if (child == 0) {
        /* No address randomization: the heap then starts right after the
         * bss, where a BSD kernel puts it, and break() can grow it. */
        personality(ADDR_NO_RANDOMIZE);
        ptrace(PTRACE_TRACEME, 0, 0, 0);
        raise(SIGSTOP);
        execv(argv[a], argv + a);
        perror(argv[a]);
        _exit(127);
    }

    int st;
    waitpid(child, &st, 0);
    ptrace(PTRACE_SETOPTIONS, child, 0,
           (void *)(long)(PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL | PTRACE_O_TRACEEXEC));

    int      started = 0, skip = 0, in_call = 0, extra = X_none, sig = 0, grow = 0;
    uint32_t bnr = 0, arg[8], scratch = 0;
    struct user_regs_struct saved;

    for (;;) {
        if (ptrace(PTRACE_SYSCALL, child, 0, (void *)(long)sig) < 0)
            break;
        sig = 0;
        if (waitpid(child, &st, 0) < 0)
            break;
        if (WIFEXITED(st))
            return WEXITSTATUS(st);
        if (WIFSIGNALED(st)) {
            fprintf(stderr, "bsdrun: program killed by signal %d\n", WTERMSIG(st));
            return 128 + WTERMSIG(st);
        }
        if (!WIFSTOPPED(st))
            continue;
        if (WSTOPSIG(st) == SIGTRAP && (st >> 16) == PTRACE_EVENT_EXEC) {
            /* The next stop is the way out of execve, a Linux call. */
            started = 1;
            skip = 1;
            continue;
        }
        if (WSTOPSIG(st) != (SIGTRAP | 0x80)) {
            sig = WSTOPSIG(st) == SIGTRAP ? 0 : WSTOPSIG(st);
            continue;
        }
        if (!started)
            continue; /* the execve itself */
        if (skip) {
            skip = 0;
            continue;
        }

        struct user_regs_struct r;
        ptrace(PTRACE_GETREGS, child, 0, &r);

        if (!in_call) {
            in_call = 1;
            extra = X_none;
            bnr = (uint32_t)R_NR(r);
            uint32_t sp = (uint32_t)R_SP(r);
            for (int i = 0; i < 8; i++)
                arg[i] = peek32(sp + 4 + 4 * i);
            long     nr = -1;
            uint32_t la[6] = { 0 };
            long     call = bnr;
            if (os == OS_OPENBSD)
                call = obsd_call(bnr);
            else if (call == O_sysctl || call == O_SYSCTL || call == O_LSEEK_NOPAD ||
                     call == O_GETTIMEOFDAY64 || call == O_GETDENTS64)
                call = -1;
            switch (call) {
            case B_exit: nr = L_exit_group; la[0] = arg[0]; break;
            case B_read: nr = L_read; goto three;
            case B_write: nr = L_write; goto three;
            case B_open:
                nr = L_open; la[0] = arg[0]; la[1] = open_flags(arg[1]); la[2] = arg[2];
                break;
            case B_close: nr = L_close; goto one;
            case B_unlink: nr = L_unlink; goto one;
            case B_chdir: nr = L_chdir; goto one;
            case B_break:
                if (!pie) {
                    nr = L_brk; la[0] = arg[0]; extra = X_break;
                    break;
                }
                if (!heap_end)
                    find_heap_end();
                if (arg[0] <= heap_end) {
                    nr = L_getpid; extra = X_pbreak; grow = 0; /* already there */
                    break;
                }
                /* mmap2(heap_end, ..., PROT_READ | PROT_WRITE,
                 * MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE) */
                nr = L_mmap2; la[0] = heap_end; la[1] = ((arg[0] + 4095) & ~4095u) - heap_end;
                la[2] = 3; la[3] = 0x100022; la[4] = (uint32_t)-1; extra = X_pbreak; grow = 1;
                break;
            case B_getpid: nr = L_getpid; break;
            case B_getuid: nr = L_getuid32; break;
            case B_getppid: nr = L_getppid; break;
            case B_access: nr = L_access; goto two;
            case B_kill: nr = L_kill; la[0] = arg[0]; la[1] = linux_sig(arg[1]); break;
            case B_ioctl:
                nr = L_ioctl; la[0] = arg[0]; la[1] = arg[1]; la[2] = arg[2];
                if (arg[1] == 0x402c7413) /* TIOCGETA, for isatty */
                    la[1] = 0x5401;       /* TCGETS */
                else
                    nr = -1;
                break;
            case B_gettimeofday: nr = L_gettimeofday; goto two;
            case B_rename: nr = L_rename; goto two;
            case B_mkdir: nr = L_mkdir; goto two;
            case B_rmdir: nr = L_rmdir; goto one;
            case B_chmod: nr = L_chmod; goto two;
            case B_fchmod: nr = L_fchmod; goto two;
            case B_symlink: nr = L_symlink; goto two;
            case B_readlink: nr = L_readlink; goto three;
            case B_truncate: case B_ftruncate:
                /* (path or fd, pad, off_t) -> truncate64(path or fd, lo, hi) */
                nr = call == B_truncate ? L_truncate64 : L_ftruncate64;
                la[0] = arg[0]; la[1] = arg[2]; la[2] = arg[3];
                break;
            case F_truncate: case F_ftruncate:
                if (os != OS_FREEBSD)
                    break;
                nr = call == F_truncate ? L_truncate64 : L_ftruncate64;
                goto three;
            case B_stat: case N_stat:
                if ((call == B_stat) == (os == OS_NETBSD))
                    break;
                nr = L_stat64; extra = X_stat; goto two;
            case B_lstat: case N_lstat:
                if ((call == B_lstat) == (os == OS_NETBSD))
                    break;
                nr = L_lstat64; extra = X_stat; goto two;
            case B_fstat: case N_fstat:
                if ((call == B_fstat) == (os == OS_NETBSD))
                    break;
                nr = L_fstat64; extra = X_stat; goto two;
            case O_SYSCTL:
                /* sysctl(name, namelen, old, oldlenp, new, newlen): only
                 * kern.osrevision, answered here. The Linux call made is
                 * getpid, which does nothing. */
                nr = L_getpid; extra = X_sysctl;
                break;
            case O_GETTIMEOFDAY64:
                nr = L_gettimeofday; extra = X_tv64; goto two;
            case B_getdirentries: case N_getdents: case N_getdents30:
            case F_getdirentries64: case O_GETDENTS64:
                /* getdents64(fd, buf, half of the size): the BSD entries
                 * made from them on the way out fit in buf. */
                dent_form = call == F_getdirentries64 ? 1
                            : call == N_getdents30 ? 2
                            : call == O_GETDENTS64 ? 3 : 0;
                if ((call == N_getdents30 && os != OS_NETBSD) ||
                    (call == F_getdirentries64 && os != OS_FREEBSD))
                    break;
                nr = L_getdents64; la[0] = arg[0]; la[1] = arg[1]; la[2] = arg[2] / 2;
                extra = X_dents;
                break;
            case O_LSEEK_NOPAD:
                /* lseek(fd, off_t, whence) -> _llseek(fd, hi, lo, &res, whence) */
                scratch = (sp - 256) & ~7u;
                nr = L_llseek; la[0] = arg[0]; la[1] = arg[2]; la[2] = arg[1];
                la[3] = scratch; la[4] = arg[3]; extra = X_lseek;
                break;
            case B_lseek:
                /* lseek(fd, pad, off_t, whence) -> _llseek(fd, hi, lo, &res,
                 * whence), with the result below the program's stack. */
                scratch = (sp - 256) & ~7u;
                nr = L_llseek; la[0] = arg[0]; la[1] = arg[3]; la[2] = arg[2];
                la[3] = scratch; la[4] = arg[4]; extra = X_lseek;
                break;
            case B_mmap: {
                /* mmap(addr, len, prot, flags, fd, pad, off_t) */
                uint32_t f = arg[3], lf = f & 0x13; /* SHARED, PRIVATE, FIXED */
                if (f & 0x1000)
                    lf |= 0x20; /* MAP_ANON */
                nr = L_mmap2; la[0] = arg[0]; la[1] = arg[1]; la[2] = arg[2];
                la[3] = lf; la[4] = (f & 0x1000) ? (uint32_t)-1 : arg[4];
                la[5] = (uint32_t)(((uint64_t)arg[7] << 32 | arg[6]) >> 12);
                break;
            }
            default: break;
            three: la[2] = arg[2]; /* fall through */
            two: la[1] = arg[1];   /* fall through */
            one: la[0] = arg[0]; break;
            }
            saved = r;
            if (verbose)
                fprintf(stderr, "bsdrun: syscall %u(%#x, %#x, %#x, %#x)%s\n", bnr,
                        arg[0], arg[1], arg[2], arg[3], nr < 0 ? " not translated" : "");
            R_NR(r) = (unsigned long)nr;
            R_BX(r) = la[0]; R_CX(r) = la[1]; R_DX(r) = la[2];
            R_SI(r) = la[3]; R_DI(r) = la[4]; R_BP(r) = la[5];
            ptrace(PTRACE_SETREGS, child, 0, &r);
            /* Keep the registers the program passed for the way out. */
            continue;
        }

        in_call = 0;
        int32_t res = (int32_t)R_AX(r);
        uint32_t edx = 0;
        int      err = 0;
        if (res < 0 && res > -4096) {
            err = -res;
        } else {
            switch (extra) {
            case X_break:
                /* Linux's brk returns the break it now has. */
                if ((uint32_t)res < arg[0])
                    err = 12; /* ENOMEM */
                res = 0;
                break;
            case X_stat: {
                unsigned char b[128];
                uint32_t      p = arg[1];
                if (rmem(p, b, BSD_STAT_SIZE) == 0) {
                    stat_to_bsd(b);
                    wmem(p, b, BSD_STAT_SIZE);
                }
                break;
            }
            case X_pbreak:
                if (grow) {
                    if ((uint32_t)res != heap_end)
                        err = 12; /* ENOMEM */
                    else
                        heap_end = (arg[0] + 4095) & ~4095u;
                }
                res = 0;
                break;
            case X_sysctl: {
                uint32_t mib[2] = { 0, 0 }, len = 0;
                rmem(arg[0], mib, sizeof mib);
                if (arg[1] != 2 || mib[0] != 1 || mib[1] != 3) {
                    err = 22; /* EINVAL: only kern.osrevision */
                    break;
                }
                if (arg[2] && arg[3] && rmem(arg[3], &len, 4) == 0 && len >= 4) {
                    wmem(arg[2], &osrev, 4);
                    len = 4;
                    wmem(arg[3], &len, 4);
                }
                res = 0;
                break;
            }
            case X_tv64: {
                /* Linux's 32-bit struct timeval to {int64_t sec; long usec}. */
                int32_t tv[2];
                if (arg[0] && rmem(arg[0], tv, 8) == 0) {
                    unsigned char b[12];
                    int64_t       sec = tv[0];
                    memcpy(b, &sec, 8);
                    memcpy(b + 8, &tv[1], 4);
                    wmem(arg[0], b, 12);
                }
                break;
            }
            case X_dents: {
                unsigned char *l = malloc((size_t)res + 1), *b = malloc(2 * (size_t)res + 1);
                if (l && b && rmem(arg[1], l, (size_t)res) == 0) {
                    size_t out = dents_to_bsd(l, (size_t)res, b);
                    wmem(arg[1], b, out);
                    res = (int32_t)out;
                } else {
                    err = 12; /* ENOMEM */
                }
                free(l);
                free(b);
                break;
            }
            case X_lseek: {
                uint64_t off = 0;
                rmem(scratch, &off, 8);
                res = (int32_t)(uint32_t)off;
                edx = (uint32_t)(off >> 32);
                break;
            }
            }
        }
        if (err) {
            R_AX(r) = bsd_errno(err);
            R_FL(r) |= 1;
            if (verbose)
                fprintf(stderr, "bsdrun:   error %u\n", (unsigned)R_AX(r));
        } else {
            R_AX(r) = (uint32_t)res;
            R_DX(r) = edx;
            R_FL(r) &= ~1ul;
        }
        /* The other registers come back as the program left them. */
        R_IP(saved) = R_IP(r);
        R_NR(saved) = R_NR(r);
        R_AX(saved) = R_AX(r);
        R_DX(saved) = err ? R_DX(saved) : R_DX(r);
        R_FL(saved) = R_FL(r);
        ptrace(PTRACE_SETREGS, child, 0, &saved);
    }
    return 1;
}
