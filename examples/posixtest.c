/*
 * SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
 * Copyright (c) 2026 clang-retro contributors
 *
 * A test of the POSIX and XSI calls of the UNIX sysroots: processes,
 * signals, threads, semaphores, directories, memory maps, time, select,
 * ucontext and some library calls. Each test writes "ok NAME" or
 * "FAIL NAME". The last line is "posixtest: done".
 *
 * The arguments "nosignal" and "nommap" skip the tests of signal
 * handlers and of mmap, for an emulator that cannot do them.
 */
#define _XOPEN_SOURCE 500
#define _DEFAULT_SOURCE /* MAP_ANONYMOUS */
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <glob.h>
#include <pthread.h>
#include <semaphore.h>
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/select.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/utsname.h>
#include <sys/wait.h>
#include <time.h>
#include <ucontext.h>
#include <unistd.h>
#include <wordexp.h>

static int failures;

/* Write the result of one test. */
static void
check(const char *name, int ok)
{
    printf("%s %s\n", ok ? "ok  " : "FAIL", name);
    if (!ok)
        failures++;
}

/* Make a child that exits with status 3, and wait for it. */
static void
test_fork(void)
{
    int   st = 0;
    pid_t pid = fork();
    if (pid == 0)
        _exit(3);
    check("fork", pid > 0);
    check("waitpid", waitpid(pid, &st, 0) == pid && WIFEXITED(st) && WEXITSTATUS(st) == 3);
}

/* Send a string through a pipe from a child process. */
static void
test_pipe(void)
{
    int   fds[2];
    char  buf[16] = { 0 };
    pid_t pid;
    check("pipe", pipe(fds) == 0);
    pid = fork();
    if (pid == 0) {
        close(fds[0]);
        write(fds[1], "hello", 5);
        _exit(0);
    }
    close(fds[1]);
    check("pipe read", read(fds[0], buf, sizeof(buf)) == 5 && !strcmp(buf, "hello"));
    close(fds[0]);
    waitpid(pid, NULL, 0);
}

static volatile sig_atomic_t got_sig;

/* Keep the number of the signal. */
static void
on_sig(int sig)
{
    got_sig = sig;
}

/* Send SIGUSR1 to this process, and block and unblock it. */
static void
test_signal(void)
{
    struct sigaction sa;
    sigset_t         set, old;

    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = on_sig;
    sigemptyset(&sa.sa_mask);
    check("sigaction", sigaction(SIGUSR1, &sa, NULL) == 0);
    got_sig = 0;
    kill(getpid(), SIGUSR1);
    check("signal delivered", got_sig == SIGUSR1);

    sigemptyset(&set);
    sigaddset(&set, SIGUSR1);
    sigprocmask(SIG_BLOCK, &set, &old);
    got_sig = 0;
    raise(SIGUSR1);
    check("signal blocked", got_sig == 0);
    sigpending(&set);
    check("sigpending", sigismember(&set, SIGUSR1));
    sigprocmask(SIG_SETMASK, &old, NULL);
    check("signal unblocked", got_sig == SIGUSR1);
}

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t  cond = PTHREAD_COND_INITIALIZER;
static int             counter, ready;
static sem_t           sem;

/* Add to the counter many times, and give the CPU to other threads. */
static void *
worker(void *arg)
{
    int i;
    for (i = 0; i < 1000; i++) {
        pthread_mutex_lock(&lock);
        counter++;
        pthread_mutex_unlock(&lock);
        if (i % 100 == 0)
            sched_yield();
    }
    pthread_mutex_lock(&lock);
    ready++;
    pthread_cond_signal(&cond);
    pthread_mutex_unlock(&lock);
    sem_post(&sem);
    return arg;
}

/* Start four threads and wait for them. */
static void
test_threads(void)
{
    pthread_t t[4];
    void     *r;
    int       i, ok = 1;

    sem_init(&sem, 0, 0);
    for (i = 0; i < 4; i++)
        ok &= pthread_create(&t[i], NULL, worker, (void *)(long)i) == 0;
    check("pthread_create", ok);
    pthread_mutex_lock(&lock);
    while (ready < 4)
        pthread_cond_wait(&cond, &lock);
    pthread_mutex_unlock(&lock);
    check("pthread_cond_wait", ready == 4);
    for (i = 0; i < 4; i++)
        sem_wait(&sem);
    for (i = 0; i < 4; i++)
        ok &= pthread_join(t[i], &r) == 0 && r == (void *)(long)i;
    check("pthread_join", ok);
    check("mutex counter", counter == 4000);
    sem_destroy(&sem);
}

/* The directory of this program. */
static char dir[1024] = ".";

/* Find this program in its directory. */
static void
test_dir(char *argv0)
{
    const char    *slash = strrchr(argv0, '/');
    const char    *base = slash ? slash + 1 : argv0;
    DIR           *d;
    struct dirent *e;
    int            found = 0;
    char           cwd[1024];

    if (slash && slash != argv0 && (size_t)(slash - argv0) < sizeof(dir)) {
        memcpy(dir, argv0, (size_t)(slash - argv0));
        dir[slash - argv0] = '\0';
    }
    d = opendir(dir);

    check("opendir", d != NULL);
    while (d && (e = readdir(d)))
        if (!strcmp(e->d_name, base))
            found = 1;
    if (d)
        closedir(d);
    check("readdir", found);
    check("getcwd", getcwd(cwd, sizeof(cwd)) && cwd[0] == '/');
}

/* Map anonymous memory, write to it and remove it. */
static void
test_mmap(void)
{
    char *p = mmap(NULL, 65536, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    check("mmap", p != MAP_FAILED);
    if (p != MAP_FAILED) {
        p[0] = 1;
        p[65535] = 2;
        check("mmap memory", p[0] == 1 && p[65535] == 2 && p[1000] == 0);
        check("munmap", munmap(p, 65536) == 0);
    }
}

/* Sleep for 20 ms and read the clock. */
static void
test_time(void)
{
    struct timespec a, b, d = { 0, 20000000 };
    clock_gettime(CLOCK_REALTIME, &a);
    check("nanosleep", nanosleep(&d, NULL) == 0);
    clock_gettime(CLOCK_REALTIME, &b);
    check("clock_gettime", b.tv_sec > a.tv_sec || b.tv_nsec >= a.tv_nsec);
}

/* Wait for a pipe to be readable with select. */
static void
test_select(void)
{
    int            fds[2];
    fd_set         r;
    struct timeval tv = { 0, 0 };
    pipe(fds);
    FD_ZERO(&r);
    FD_SET(fds[0], &r);
    check("select empty", select(fds[0] + 1, &r, NULL, NULL, &tv) == 0);
    write(fds[1], "x", 1);
    FD_ZERO(&r);
    FD_SET(fds[0], &r);
    tv.tv_sec = 1;
    check("select ready", select(fds[0] + 1, &r, NULL, NULL, &tv) == 1 && FD_ISSET(fds[0], &r));
    close(fds[0]);
    close(fds[1]);
}

static ucontext_t main_uc, func_uc;
static int        uc_ran;

/* Run on the stack of makecontext, and go back to main. */
static void
uc_func(int a, int b)
{
    uc_ran = a + b;
    swapcontext(&func_uc, &main_uc);
}

/* Switch to a function on its own stack and back. OpenBSD stops a
 * program whose stack is not MAP_STACK memory, thus the stack comes
 * from mmap when the system can map memory. */
static void
test_ucontext(int use_mmap)
{
    static char stack[16384];
    char       *sp = stack;
#ifdef MAP_STACK
    if (use_mmap) {
        sp = mmap(NULL, sizeof(stack), PROT_READ | PROT_WRITE,
                  MAP_PRIVATE | MAP_ANONYMOUS | MAP_STACK, -1, 0);
        if (sp == MAP_FAILED)
            sp = stack;
    }
#else
    (void)use_mmap;
#endif
    getcontext(&func_uc);
    func_uc.uc_stack.ss_sp = sp;
    func_uc.uc_stack.ss_size = sizeof(stack);
    func_uc.uc_link = &main_uc;
    makecontext(&func_uc, (void (*)(void))uc_func, 2, 40, 2);
    check("swapcontext", swapcontext(&main_uc, &func_uc) == 0 && uc_ran == 42);
}

/* Library calls that use the system calls. glob looks in the directory
 * of this program, because the current directory can be empty. */
static void
test_library(void)
{
    struct utsname u;
    char           pat[1040];
    glob_t         g;
    wordexp_t      w;
    jmp_buf        jb;
    volatile int   n = 0;

    check("uname", uname(&u) == 0 && u.sysname[0]);
    printf("     %s %s %s\n", u.sysname, u.release, u.machine);
    snprintf(pat, sizeof(pat), "%s/*", dir);
    check("glob", glob(pat, 0, NULL, &g) == 0 && g.gl_pathc > 0);
    globfree(&g);
    check("wordexp", wordexp("a 'b c' d", &w, 0) == 0 && w.we_wordc == 3
                         && !strcmp(w.we_wordv[1], "b c"));
    wordfree(&w);
    check("crypt", !strcmp(crypt("test", "aa"), "aaqPiZY5xR5l."));
    if (_setjmp(jb) == 0) {
        n = 1;
        _longjmp(jb, 1);
    }
    check("_setjmp", n == 1);
}

/* Return nonzero if the arguments have word. */
static int
has_arg(int argc, char **argv, const char *word)
{
    int i;
    for (i = 1; i < argc; i++)
        if (!strcmp(argv[i], word))
            return 1;
    return 0;
}

/* Run each test and write the number of failures. */
int
main(int argc, char **argv)
{
    setvbuf(stdout, NULL, _IONBF, 0);
    test_fork();
    test_pipe();
    if (!has_arg(argc, argv, "nosignal"))
        test_signal();
    test_threads();
    test_dir(argv[0]);
    if (!has_arg(argc, argv, "nommap"))
        test_mmap();
    test_time();
    test_select();
    test_ucontext(!has_arg(argc, argv, "nommap"));
    test_library();
    printf("posixtest: done, %d failures\n", failures);
    return failures != 0;
}
