// What software TSO costs per memory access on this CPU.
// FEX turns each x86 load/store into one of these ARM sequences (CLAUDE.md "Known costs"):
//   plain : LDR / STR            (no TSO, FEX "Aus" or non-shared memory)
//   rcpc  : LDAPR / STLR         (TSO with FEAT_LRCPC, what FEX uses on Apple M-series)
//   acq   : LDAR / STLR          (TSO without LRCPC)
//   dmb   : LDR+DMB ISHLD / DMB ISH+STR  (barrier-based fallback)
// Kernel: load, add, store, 4x unrolled, over a buffer. Reports ns per (load+store) pair.
#include "common.h"
#include <string.h>

#define STEP(L, S) L " x4, [x0]\n add x4, x4, #1\n" S "\n add x0, x0, #8\n add x1, x1, #8\n"
#define LOOP(NAME, L, S)                                                        \
  static void NAME(uint64_t *src, uint64_t *dst, uint64_t n4) {                 \
    __asm__ volatile("mov x0, %0\n mov x1, %1\n mov x2, %2\n"                   \
                     "1:\n" STEP(L, S) STEP(L, S) STEP(L, S) STEP(L, S)         \
                     "subs x2, x2, #1\n b.ne 1b\n"                              \
                     :: "r"(src), "r"(dst), "r"(n4) : "x0", "x1", "x2", "x4", "memory", "cc"); }

LOOP(k_plain, "ldr",   "str x4, [x1]")
LOOP(k_rcpc,  "ldapr", "stlr x4, [x1]")
LOOP(k_acq,   "ldar",  "stlr x4, [x1]")
LOOP(k_dmb,   "ldr",   "dmb ishld\n dmb ish\n str x4, [x1]")
// ldr then a load-barrier, a full barrier before the store: roughly what a barrier-only TSO port emits.

typedef void (*kern)(uint64_t*, uint64_t*, uint64_t);
static const struct { const char *name; kern f; } K[] = {
  {"plain", k_plain}, {"rcpc", k_rcpc}, {"acq", k_acq}, {"dmb", k_dmb}};

typedef struct { kern f; size_t words; int reps; double ns; } job;

static double run(kern f, size_t words, int reps) {
  uint64_t *src, *dst;
  if (posix_memalign((void**)&src, 16384, words * 8) || posix_memalign((void**)&dst, 16384, words * 8)) abort();
  memset(src, 1, words * 8); memset(dst, 0, words * 8);
  f(src, dst, words / 4);                         // warm up
  // Repeat small buffers inside one timed sample so each sample is >= ~0.5 ms
  // (mach_absolute_time ticks are ~42 ns, too coarse for one pass over 8 KB).
  int inner = words < 65536 ? (int)(65536 * 8 / words) : 1;
  double best = 1e30;
  for (int r = 0; r < reps; r++) {
    uint64_t t = now_ns();
    for (int i = 0; i < inner; i++) f(src, dst, words / 4);
    double ns = (double)(now_ns() - t) / ((double)words * inner);
    if (ns < best) best = ns;
  }
  free(src); free(dst);
  return best;
}

static void *thread_main(void *p) { prefer_p_cores(); job *j = p; j->ns = run(j->f, j->words, j->reps); return NULL; }

int main(void) {
  prefer_p_cores();
  const struct { const char *name; size_t words; int reps; } sets[] = {
    {"L1_16KB", 16384 / 8 / 2, 50}, {"L2_2MB", (2u << 20) / 8 / 2, 60}, {"DRAM_256MB", (256u << 20) / 8 / 2, 4}};
  for (size_t s = 0; s < 3; s++) {
    double base = 0;
    for (size_t k = 0; k < 4; k++) {
      double ns = run(K[k].f, sets[s].words, sets[s].reps);
      if (k == 0) base = ns;
      char v[64]; snprintf(v, sizeof v, "%s_%s_1thr", K[k].name, sets[s].name);
      row("tso_cost", v, "ns_per_pair", ns, "ns");
      row("tso_cost", v, "vs_plain", ns / base, "x");
    }
  }
  // 4 threads, private buffers: do barriers get worse when several cores do them at once?
  for (size_t k = 0; k < 4; k++) {
    pthread_t t[4]; job j[4];
    for (int i = 0; i < 4; i++) { j[i] = (job){K[k].f, (2u << 20) / 8 / 2, 60, 0}; pthread_create(&t[i], NULL, thread_main, &j[i]); }
    double sum = 0; for (int i = 0; i < 4; i++) { pthread_join(t[i], NULL); sum += j[i].ns; }
    char v[64]; snprintf(v, sizeof v, "%s_L2_2MB_4thr", K[k].name);
    row("tso_cost", v, "ns_per_pair", sum / 4, "ns");
  }
  return 0;
}
