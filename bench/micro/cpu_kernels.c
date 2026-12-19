// Small CPU kernels for comparing native arm64 with x86-64 under FEX (and host vs VM).
// Scalar on purpose: build with -O2 -fno-vectorize -fno-slp-vectorize -ffp-contract=off so both
// architectures run the same kind of code (no FMA fusion on arm64 only), and FEX's scalar path
// (TSO emulation on in its default config) is what gets measured. Each kernel runs 5 times; the best run is reported.
// Output: key=value lines (kernel_metric=value).
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static double now_s(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec + t.tv_nsec / 1e9; }
static volatile uint64_t sink;

static void k_int(void)            /* integer ALU: xorshift + multiply mix */
{
    uint64_t x = 88172645463325252ull, acc = 0;
    for (long i = 0; i < 200000000; i++) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; acc += x * 0x9E3779B97F4A7C15ull; }
    sink = acc;
}

#define MM 192
static float A[MM][MM], B[MM][MM], C[MM][MM];
static void k_fp(void)             /* scalar float matrix multiply */
{
    for (int r = 0; r < 4; r++)
        for (int i = 0; i < MM; i++)
            for (int j = 0; j < MM; j++) { float s = 0; for (int k = 0; k < MM; k++) s += A[i][k] * B[k][j]; C[i][j] = s; }
    sink = (uint64_t)C[1][2];
}

#define MB (64u << 20)
static uint8_t *src, *dst;
static void k_memcpy(void)         /* reading dst after each copy keeps the compiler from dropping copies */
{
    uint64_t s = 0;
    for (int r = 0; r < 10; r++) { memcpy(dst, src, MB); s += dst[(size_t)r * 4099]; src[r] = (uint8_t)r; }
    sink = s;
}

static uint32_t *arr;
static void k_load(void)           /* scalar loads + stores over 64 MiB (memory ordering cost under FEX) */
{
    uint64_t s = 0;
    for (int r = 0; r < 4; r++) for (size_t i = 0; i < MB / 4; i++) { s += arr[i]; arr[i] = (uint32_t)s; }
    sink = s;
}

static uint64_t counter;
static void *atomic_worker(void *a) { (void)a; for (int i = 0; i < 5000000; i++) __atomic_fetch_add(&counter, 1, __ATOMIC_SEQ_CST); return NULL; }
static void k_atomic(void)         /* 4 threads, one shared counter */
{
    pthread_t th[4];
    for (int i = 0; i < 4; i++) pthread_create(&th[i], NULL, atomic_worker, NULL);
    for (int i = 0; i < 4; i++) pthread_join(th[i], NULL);
}

static double best(void (*f)(void)) { double b = 1e9; for (int r = 0; r < 5; r++) { double t0 = now_s(); f(); double t = now_s() - t0; if (t < b) b = t; } return b; }

int main(void)
{
    for (int i = 0; i < MM; i++) for (int j = 0; j < MM; j++) { A[i][j] = (float)(i + j) / MM; B[i][j] = (float)(i - j) / MM; }
    src = malloc(MB); dst = malloc(MB); arr = malloc(MB);
    memset(src, 1, MB); memset(dst, 0, MB); for (size_t i = 0; i < MB / 4; i++) arr[i] = (uint32_t)i;

    double t;
    t = best(k_int);    printf("int_ns_per_iter=%.3f\n", t * 1e9 / 200000000);
    t = best(k_fp);     printf("fp_gflops=%.3f\n", 4.0 * 2 * MM * MM * MM / t / 1e9);
    t = best(k_memcpy); printf("memcpy_gb_s=%.2f\n", 10.0 * MB / t / 1e9);
    t = best(k_load);   printf("loadstore_gb_s=%.2f\n", 4.0 * MB / t / 1e9);
    t = best(k_atomic); printf("atomic4t_ns_per_op=%.2f\n", t * 1e9 / 20000000);
    return 0;
}
