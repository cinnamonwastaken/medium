# V8: faster locks for the Rosetta backend

Status: **prototype, not in the Mac app.** The idea also went into the Android engine, see below. This patch changes Wine's own `wineserver` and `ntdll.so`, which are x86-64 Mach-O
files: shipping them needs the owner's decision (hard rule 1). It has never run a real game or Steam.

Problem: Wine asks its server for nearly every event, semaphore and mutex. Under Rosetta one such question costs 7 to 19 µs.
Wine 11 can skip the server on Linux (ntsync); macOS has nothing like it.

Idea: `wine-11.23-fast-sync.patch` (against WineHQ's wine-11.23, LGPL 2.1 or later like Wine) plugs into Wine's ntsync hooks. The
objects lie in memory all processes of a bottle share, are taken without locks, and waiting uses macOS's `__ulock`.
Off unless `MEDIUM_SYNC=1` is set when the server starts.

Measured on an M5 with Rosetta, WineHQ 11.23 and DXMT v0.81, off → on. Own test programs, two rounds each:

| Test | off | on |
|---|---|---|
| two threads waking each other (`sync.c`) | 19 µs | 7.7 µs |
| SetEvent, nobody waiting | 7.1-7.8 µs | 0.39 µs |
| free mutex, lock and unlock | 16-17 µs | 0.78 µs |
| one job each to 8 threads | 120 µs | 42 µs |
| WaitOnAddress, critical section, Sleep | | unchanged |
| D3D11, 400 small jobs a frame (`game2.c`) | 192 / 190 fps | 735 / 742 fps |
| D3D11, 100 medium jobs | 380 / 377 fps | 460 / 457 fps |
| D3D11, 50 large jobs | 175 / 170 fps | 179 / 174 fps |

The Direct3D tests draw past the display's limit. With every frame shown both stop at 120 fps, and the slowest 1 % is a little
lower with the prototype (82 → 66/67, 83 → 79/78). So a gain can only be expected in games that are held up by many small
handovers between threads; games limited by the graphics chip or by one busy thread gain nothing.

`stress.c` (64 and 32 bit) checks that no wake-up is lost, that timeouts, alerts, abandoned mutexes and waits on several objects work.

## On Android

Medium's Android engine carries the same idea (`patches/wine/0003-android-fast-waits-and-fences.patch`): threads wait without a trip to the wineserver.
It ships **switched off** and is on only with `MEDIUM_SYNC=1`. Reason: 8 stress runs in a row passed (4 in 64 bit, 4 in 32 bit), but one earlier run
stood still and the cause is not known. It is not tried with real games. Nothing there is x86-64 Mach-O, so hard rule 1 does not stand in the way.

> [!WARNING]
> A review found holes (waiters that are killed or suspended, pulse, waiting for the same object twice). They are closed in the phone version,
> **not** in the Mac prototype in this folder.

Nothing Phone (3), own 64-bit test programs, switch off → on. Measured **before** the fixes named above:

| Test | off | on |
|---|---|---|
| event ping-pong, 10,000 times | 842 ms | 379 ms |
| 200 frames of 48 jobs, handed over by semaphore | 441 ms | 47.7 ms |
| condition variable | 55 ms | 43 ms |
| scene limited by the graphics chip | 81.3 fps | 83.4 fps |

The same patch also lets display fences travel with the frames. That part is on, and off with `WINEANDROIDFENCES=0`.

Open (Mac): build it from wine-staging's source, so it matches the Wine that Medium downloads; real games; Steam; the lower 1 %.
