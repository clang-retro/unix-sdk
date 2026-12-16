// Prints the bits of the results of long double and double arithmetic:
// division, conversions and a value kept across setjmp. The tests compare
// the output with the output of the same program on an x86 host, which
// has the same 80-bit long double format. The program prints bits, not
// decimal numbers, because printf of each C library rounds in its own
// way.
#include <setjmp.h>
#include <stdio.h>
#include <string.h>

static volatile long double la[] = {1.0L, 2.0L, 10.0L, 1e300L, 3.0L, 7.0L,
                                    1.0L / 1024, 123456789.0L, -5.5L, 0.0L};
static volatile double da[] = {1.0, 2.0, 10.0, 1e300, 3.0, 7.0, 0.125,
                               123456789.0, -5.5, 0.0};
#define N (int)(sizeof la / sizeof la[0])

/* Print the sign and exponent word and the significand of x. The sign of
   a NaN is not printed. */
static void ldbits(long double x) {
  unsigned long long sig;
  unsigned short se;
  memcpy(&sig, (const char *)&x, 8);
  memcpy(&se, (const char *)&x + 8, 2);
  if (x != x)
    se &= 0x7fff;
  printf(" %04x:%016llx", se, sig);
}

/* Print the bits of x. The sign of a NaN is not printed, because the
   default NaN of x86 is negative and the default NaN of IA-64 is
   positive. */
static void dbits(double x) {
  unsigned long long b;
  memcpy(&b, &x, 8);
  if (x != x)
    b &= ~(1ULL << 63);
  printf(" %016llx", b);
}

static jmp_buf jb;
__attribute__((noinline)) static void jump(void) { longjmp(jb, 1); }

int main(void) {
  for (int i = 0; i < N; ++i)
    for (int j = 0; j < N; ++j) {
      printf("div %d %d", i, j);
      ldbits(la[i] / la[j]);
      dbits(da[i] / da[j]);
      putchar('\n');
    }
  for (int i = 0; i < N - 1; ++i) {
    printf("conv %d %lld", i, (long long)la[i]);
    ldbits((long double)(long long)da[i]);
    putchar('\n');
  }
  // A value in a floating-point register that a call keeps must survive
  // longjmp.
  volatile long double keep = la[2] / la[4];
  if (!setjmp(jb))
    jump();
  printf("setjmp");
  ldbits(keep);
  printf("\nprintf %.6Lf %.3f\n", la[2] / la[4], da[2] / da[4]);
  return 0;
}
