# V2: FEX ARM64EC + WoW64 inside native Wine
Status: **open**. Needs V1.
Test: put libarm64ecfex.dll and libwow64fex.dll in system32, set
HKLM\Software\Microsoft\Wow64\amd64 = libarm64ecfex.dll and \x86 = libwow64fex.dll
(the launcher writes these on bottle setup), then run a 64-bit and a 32-bit x86 hello.exe.
Pass: both print, x18 survives a signal (run a SIGALRM storm while in PE code).
