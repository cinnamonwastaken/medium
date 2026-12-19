// Shared helpers for Medium micro-benchmarks. Output: CSV rows on stdout.
#pragma once
#include <mach/mach_time.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <pthread.h>

static double ns_per_tick(void) {
  static double f = 0;
  if (!f) { mach_timebase_info_data_t tb; mach_timebase_info(&tb); f = (double)tb.numer / tb.denom; }
  return f;
}
static inline uint64_t now_ns(void) { return (uint64_t)(mach_absolute_time() * ns_per_tick()); }

__attribute__((unused)) static int cmp_d(const void *a, const void *b) { double x = *(double*)a, y = *(double*)b; return (x > y) - (x < y); }
__attribute__((unused)) static double pct(double *v, int n, double p) { qsort(v, n, sizeof *v, cmp_d); return v[(int)(p * (n - 1))]; }

static void row(const char *bench, const char *variant, const char *metric, double value, const char *unit) {
  printf("%s,%s,%s,%.3f,%s\n", bench, variant, metric, value, unit);
  fflush(stdout);
}
static void prefer_p_cores(void) { pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0); }
