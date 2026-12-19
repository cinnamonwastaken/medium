# V7: cost of software TSO in FEX on M-series
Status: **open**. Needs V2.
Test: each CPU-bound benchmark title with FEX_TSOENABLED=1 vs relaxed (vector/memcpy TSO
off) vs 0, same thermal start, 3 runs each, CSV into bench/results/. Report the delta per
game; this gates Path D (see CLAUDE.md).
Host facts already seen: FEAT_LRCPC=1, FEAT_LRCPC2=1, hw.pagesize=16384 (Apple M5).
