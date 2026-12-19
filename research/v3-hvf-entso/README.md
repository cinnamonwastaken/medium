# V3: HVF exposes ACTLR_EL1 and EnTSO takes effect in a guest

Status: **half verified** (2026-12-18, Apple M5, macOS 27.3).

1. API: the macOS 27.3 SDK declares `HV_SYS_REG_ACTLR_EL1` (macOS 15+); its header says
   only the EnTSO bit (1) can be read or written.
2. Readback (`./run.sh`): set → reads 0x2, clear → reads 0x0. **PASS.**
3. Effect: **not yet tested.** Needs a store-buffering / message-passing litmus test with
   two vCPUs, MMU on and Normal cacheable memory (with MMU off all data accesses are
   Device memory, which is already strongly ordered and would prove nothing).
   Pass = reordering observed with EnTSO=0 and never with EnTSO=1 over ~10^8 iterations.
