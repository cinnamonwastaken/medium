// Path D risk check: cost of one Hypervisor.framework VM exit and re-entry (guest HVC ->
// host -> guest), versus a plain syscall. In Path D every Wine PE->unix call is such an exit.
#include "common.h"
#include <Hypervisor/Hypervisor.h>
#include <sys/mman.h>
#include <unistd.h>

#define N 200000
static double lat[N];

int main(void) {
  prefer_p_cores();
  // Syscall baseline: getppid is about the cheapest real trap.
  for (int i = 0; i < N; i++) { uint64_t a = now_ns(); (void)getppid(); lat[i] = now_ns() - a; }
  row("hvf_exit", "syscall_getppid", "median", pct(lat, N, 0.5), "ns");

  if (hv_vm_create(NULL) != HV_SUCCESS) { fprintf(stderr, "hv_vm_create failed (entitlement?)\n"); return 1; }
  uint32_t *mem = mmap(NULL, 16384, PROT_READ | PROT_WRITE, MAP_ANON | MAP_PRIVATE, -1, 0);
  mem[0] = 0xD4000002;            // hvc #0
  mem[1] = 0x17FFFFFF;            // b . - 4
  hv_vm_map(mem, 0x10000, 16384, HV_MEMORY_READ | HV_MEMORY_WRITE | HV_MEMORY_EXEC);
  hv_vcpu_t cpu; hv_vcpu_exit_t *ex;
  hv_vcpu_create(&cpu, &ex, NULL);
  hv_vcpu_set_reg(cpu, HV_REG_PC, 0x10000);
  hv_vcpu_set_reg(cpu, HV_REG_CPSR, 0x3C5);   // EL1h, interrupts masked
  for (int tso = 0; tso < 2; tso++) {
    hv_vcpu_set_sys_reg(cpu, HV_SYS_REG_ACTLR_EL1, tso ? 2 : 0);
    int bad = 0;
    for (int i = 0; i < 2000; i++) hv_vcpu_run(cpu);
    for (int i = 0; i < N; i++) {
      uint64_t a = now_ns();
      hv_vcpu_run(cpu);
      lat[i] = now_ns() - a;
      if (ex->reason != HV_EXIT_REASON_EXCEPTION || ((ex->exception.syndrome >> 26) & 0x3F) != 0x16) bad++;
    }
    const char *v = tso ? "hvc_roundtrip_entso1" : "hvc_roundtrip_entso0";
    row("hvf_exit", v, "median", pct(lat, N, 0.5), "ns");
    row("hvf_exit", v, "p99", pct(lat, N, 0.99), "ns");
    row("hvf_exit", v, "unexpected_exits", bad, "count");
  }
  hv_vcpu_destroy(cpu); hv_vm_destroy();
  return 0;
}
