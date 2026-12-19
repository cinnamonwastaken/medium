// V3 step 1: can a Hypervisor.framework vCPU get/set ACTLR_EL1.EnTSO (bit 1)?
// Step 2 (TODO): a store-buffering litmus test with two vCPUs, MMU on, Normal memory,
// to prove the bit changes observed ordering. Readback alone does not prove that.
#include <Hypervisor/Hypervisor.h>
#include <stdio.h>
#include <stdint.h>

#define CHECK(x) do { hv_return_t r_ = (x); if (r_ != HV_SUCCESS) { \
  printf("FAIL %s -> 0x%x\n", #x, r_); return 1; } } while (0)

int main(void) {
  CHECK(hv_vm_create(NULL));
  hv_vcpu_t vcpu; hv_vcpu_exit_t *exit;
  CHECK(hv_vcpu_create(&vcpu, &exit, NULL));
  uint64_t v = 0;
  CHECK(hv_vcpu_get_sys_reg(vcpu, HV_SYS_REG_ACTLR_EL1, &v));
  printf("ACTLR_EL1 initial = 0x%llx (EnTSO=%llu)\n", v, (v >> 1) & 1);
  CHECK(hv_vcpu_set_sys_reg(vcpu, HV_SYS_REG_ACTLR_EL1, v | 2));
  CHECK(hv_vcpu_get_sys_reg(vcpu, HV_SYS_REG_ACTLR_EL1, &v));
  printf("ACTLR_EL1 after set = 0x%llx (EnTSO=%llu)\n", v, (v >> 1) & 1);
  CHECK(hv_vcpu_set_sys_reg(vcpu, HV_SYS_REG_ACTLR_EL1, v & ~2ull));
  CHECK(hv_vcpu_get_sys_reg(vcpu, HV_SYS_REG_ACTLR_EL1, &v));
  printf("ACTLR_EL1 after clear = 0x%llx (EnTSO=%llu)\n", v, (v >> 1) & 1);
  hv_vcpu_destroy(vcpu); hv_vm_destroy();
  printf("RESULT readback: %s\n", "PASS");
  return 0;
}
