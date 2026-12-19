// Wake-up round trip between two threads for the primitives Wine's sync could use on macOS
// (CLAUDE.md lever 4). Wine without esync/msync asks wineserver over a socket for each wait,
// which socketpair approximates. Reports median and p99 round-trip in ns.
#include "common.h"
#include <dispatch/dispatch.h>
#include <mach/mach.h>
#include <os/os_sync_wait_on_address.h>
#include <stdatomic.h>
#include <sys/event.h>
#include <sys/socket.h>
#include <unistd.h>

#define N 100000
static double lat[N];

typedef struct { void (*wait)(int side); void (*wake)(int side); } prim;

// --- mach semaphores
static semaphore_t ms[2];
static void ms_wait(int s) { semaphore_wait(ms[s]); }
static void ms_wake(int s) { semaphore_signal(ms[s]); }
// --- dispatch semaphores
static dispatch_semaphore_t ds[2];
static void ds_wait(int s) { dispatch_semaphore_wait(ds[s], DISPATCH_TIME_FOREVER); }
static void ds_wake(int s) { dispatch_semaphore_signal(ds[s]); }
// --- pthread mutex + cond
static pthread_mutex_t pm = PTHREAD_MUTEX_INITIALIZER; static pthread_cond_t pc[2] = {PTHREAD_COND_INITIALIZER, PTHREAD_COND_INITIALIZER};
static int pflag[2];
static void pc_wait(int s) { pthread_mutex_lock(&pm); while (!pflag[s]) pthread_cond_wait(&pc[s], &pm); pflag[s] = 0; pthread_mutex_unlock(&pm); }
static void pc_wake(int s) { pthread_mutex_lock(&pm); pflag[s] = 1; pthread_cond_signal(&pc[s]); pthread_mutex_unlock(&pm); }
// --- os_sync_wait_on_address (futex-like, macOS 14.4+)
static _Atomic uint32_t fx[2];
static void fx_wait(int s) {
  for (;;) { uint32_t v = atomic_exchange(&fx[s], 0); if (v) return;
    os_sync_wait_on_address((void*)&fx[s], 0, 4, OS_SYNC_WAIT_ON_ADDRESS_NONE); }
}
static void fx_wake(int s) { atomic_store(&fx[s], 1); os_sync_wake_by_address_any((void*)&fx[s], 4, OS_SYNC_WAKE_BY_ADDRESS_NONE); }
// --- kqueue EVFILT_USER (closest thing to eventfd)
static int kq[2];
static void kq_wait(int s) { struct kevent e; kevent(kq[s], NULL, 0, &e, 1, NULL); }
static void kq_wake(int s) { struct kevent e; EV_SET(&e, 1, EVFILT_USER, 0, NOTE_TRIGGER, 0, NULL); kevent(kq[s], &e, 1, NULL, 0, NULL); }
// --- unix socketpair (wineserver-style request/reply)
static int sp[2];
static void sp_wait(int s) { char c; read(sp[s], &c, 1); }
static void sp_wake(int s) { char c = 0; write(sp[!s], &c, 1); }

static prim P;
static void *echo(void *_) { prefer_p_cores(); for (int i = 0; i < N + 1000; i++) { P.wait(1); P.wake(0); } return NULL; }

static void bench(const char *name, prim p) {
  P = p; pthread_t t; pthread_create(&t, NULL, echo, NULL);
  for (int i = 0; i < 1000; i++) { p.wake(1); p.wait(0); }      // warm up
  for (int i = 0; i < N; i++) { uint64_t a = now_ns(); p.wake(1); p.wait(0); lat[i] = now_ns() - a; }
  pthread_join(t, NULL);
  row("sync_latency", name, "rtt_median", pct(lat, N, 0.5), "ns");
  row("sync_latency", name, "rtt_p99", pct(lat, N, 0.99), "ns");
}

int main(void) {
  prefer_p_cores();
  for (int i = 0; i < 2; i++) {
    semaphore_create(mach_task_self(), &ms[i], SYNC_POLICY_FIFO, 0);
    ds[i] = dispatch_semaphore_create(0);
    kq[i] = kqueue(); struct kevent e; EV_SET(&e, 1, EVFILT_USER, EV_ADD | EV_CLEAR, 0, 0, NULL); kevent(kq[i], &e, 1, NULL, 0, NULL);
  }
  socketpair(AF_UNIX, SOCK_STREAM, 0, sp);
  bench("mach_semaphore", (prim){ms_wait, ms_wake});
  bench("os_sync_wait_on_address", (prim){fx_wait, fx_wake});
  bench("dispatch_semaphore", (prim){ds_wait, ds_wake});
  bench("pthread_cond", (prim){pc_wait, pc_wake});
  bench("kqueue_user", (prim){kq_wait, kq_wake});
  bench("unix_socket", (prim){sp_wait, sp_wake});
  return 0;
}
