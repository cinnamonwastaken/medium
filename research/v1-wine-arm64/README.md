# V1: Wine 11.23+ runs natively on arm64 macOS 27
Status: **open**. No Wine on this machine yet.
Test: build upstream Wine (>= 11.23) for arm64-apple-darwin, then
`ci/check-arm64.sh <prefix>`, `wine64 --version`, `wine cmd /c ver`, and assert
`sysctl.proc_translated == 0` for the wineserver and wine processes (the launcher's
Systemcheck does this for every process it starts).
Pass: cmd.exe and notepad.exe start; no x86_64 slice anywhere.
