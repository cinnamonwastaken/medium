# bench/
Follows the benchmark protocol in CLAUDE.md. `games.csv` is the fixed title set,
`results/` holds raw runs as CSV: one file per run, named
`YYYY-MM-DD_<config>_<game>.csv`, never overwritten.

## Launcher idle (`results/*_launcher_idle.csv`)

`top -l 7 -s 5 -pid <Medium> -stats pid,cpu,power,idlew,mem`, first sample dropped.
2026-12-18, M5, macOS 27.3, welcome screen open: 0.0 % CPU, energy impact 0.0,
idle wake-ups total stayed at 49 over 30 s (no new wake-ups), 47 MB memory.
Medium has no timers or polling; the only periodic work is the Steam QR poll (every 5 s)
while the sign-in code is on screen, and the thermal observer is event-driven and only
registered while a game runs.
