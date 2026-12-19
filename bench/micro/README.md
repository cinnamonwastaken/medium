# bench/micro/

Host-level micro-benchmarks that run without Wine/FEX. `./run.sh` builds them (arm64 only),
runs all three and writes a new `results/<date>_micro.csv` (never overwrites).

`./run-vm.sh` (Path B) runs `cpu_kernels` and `vk_roundtrip` on the host, in the VM as arm64 and as
x86-64 under FEX, plus the D3D12 draw test under Wine, into `results/<date>_pathb.csv`. Results and
caveats: `research/vm-venus/README.md`, section Measurements.

| Binary | Question |
|---|---|
| `tso_cost` | What does FEX's software TSO cost per load+store pair? Compares plain LDR/STR, LDAPR/STLR (LRCPC), LDAR/STLR, and barrier-based (DMB) code. |
| `sync_latency` | Thread wake-up round trip for Mach semaphores, `os_sync_wait_on_address`, dispatch semaphores, pthread cond, kqueue EVFILT_USER, and a unix socket (approximates a wineserver round trip). |
| `hvf_exit` | Cost of one Hypervisor.framework exit + re-entry (guest HVC) vs a syscall: the per-unix-call tax of Path D. |

## Results, 2026-12-18, Apple M5, macOS 27.3, on battery power (CSV column `power`; thermal limit not readable without root)

Run `results/2026-12-18_213032_micro.csv` (an earlier run, `213010`, has wrong L1 numbers:
one 8 KB pass was shorter than the timer's ~42 ns tick; fixed by repeating inside a sample).

**Software TSO (ns per load+store pair, 1 thread, lower is better)**

| Working set | plain | LDAPR/STLR | LDAR/STLR | DMB barriers |
|---|---|---|---|---|
| L1 16 KB | 0.37 | 0.39 (1.06×) | 0.48 (1.28×) | 1.80 (4.9×) |
| L2 2 MB | 0.24 | 0.40 (1.70×) | 0.40 (1.70×) | 28.6 (121×) |
| DRAM 256 MB | 0.24 | 0.42 (1.74×) | 0.42 (1.75×) | 40.2 (169×) |

Takeaways: with LRCPC, TSO costs ~6 % when data is in L1 and ~1.7× on streaming
memory-bound code (this kernel is the worst case: nothing but loads and stores).
Barrier-based TSO is 5–170× slower, so LRCPC is mandatory. The per-game cost (V7) still
needs real games; this is the upper bound for pure memory traffic.
"Aus" (TSO off) can only win on memory-heavy code and is unsafe for multithreaded games.

**Thread wake-up round trip (median / p99, ns)**

| Primitive | median | p99 |
|---|---|---|
| dispatch_semaphore | 1958 | 5917 |
| Mach semaphore | 2000 | 5750 |
| os_sync_wait_on_address | 2084 | 5917 |
| kqueue EVFILT_USER | 2250 | 6167 |
| pthread cond | 2417 | 6833 |
| unix socket (wineserver-like) | 3458 | 7375 |

Mach semaphores wake ~42 % faster than a socket round trip (median). This measures only the
wake-up; the bigger msync win (skipping wineserver's request handling) is not in here.

**VM exit vs syscall (median, ns)**: syscall 125, HVF exit+re-entry 667 (EnTSO on or off,
same cost). Path D adds ~0.54 µs per Wine unix call: 1000 unix calls per frame ≈ 0.5 ms,
3 % of a 60 fps frame. Measure real unix-call counts per frame before deciding (CLAUDE.md gate).
