# profiles/

Per-game FEX/Wine/DXMT settings as TOML (CLAUDE.md: never hard-code per-game tweaks).
`_default.toml` is the base. A game file is named after the exe, e.g. `witcher3.exe.toml`,
and only lists keys that differ. The launcher stores user edits in
`~/Library/Application Support/Medium/profiles/` and never writes into this folder.
