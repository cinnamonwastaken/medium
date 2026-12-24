/*
 * steamwebhelper.exe stand-in for Steam under Wine on macOS (Medium's Rosetta path).
 *
 * Steam's UI is Chromium (CEF). Chromium draws from its GPU/compositor process into a window that
 * belongs to the browser process; Wine's macOS driver does not show that cross-process drawing, so
 * every Steam window stays black. Steam's own -cef-* switches do not reach the helper, so this
 * program takes the helper's place: Medium renames the original to steamwebhelper_real.exe, puts
 * this file in its place, and this program starts the original with the same arguments plus
 * switches that keep all drawing in its own process: the GPU/compositor thread runs inside the
 * browser process (--in-process-gpu) and draws in software. --single-process also works but
 * crashes renderers (Chromium does not support it).
 * The method (rename the helper, start it with other switches) is that of play-windows-steam-on-mac,
 * MIT, Copyright (c) 2026 Daniil Efimenko: see NOTICE.txt.
 * --disable-stack-profiler: Chromium's sampling profiler copies the stack of a suspended thread and
 * read past it under Wine. Every "Unhandled page fault" in the Steam logs of 2026-12-21/22 has an
 * address that fits that copy loop in libcef.dll, and each one matches a restart of the helper; one
 * held up a game's start by 9 s. The cause is from the disassembly, not from a backtrace.
 *
 * Build: x86_64-w64-mingw32-clang -O2 -municode -mwindows -o steamwebhelper.exe steamwebhelper.c
 */
#include <windows.h>
#include <wchar.h>

static const wchar_t EXTRA[] = L" --disable-gpu --disable-gpu-compositing --in-process-gpu --disable-stack-profiler";

/* The command line after argv[0] (Windows quoting: a quoted or a plain first word). */
static const wchar_t *after_argv0(const wchar_t *cl) {
    if (*cl == L'"') {
        cl++;
        while (*cl && *cl != L'"') cl++;
        if (*cl) cl++;
    } else {
        while (*cl && *cl != L' ' && *cl != L'\t') cl++;
    }
    while (*cl == L' ' || *cl == L'\t') cl++;
    return cl;
}

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE prev, PWSTR unused, int show) {
    wchar_t self[MAX_PATH], real[MAX_PATH];
    DWORD n = GetModuleFileNameW(NULL, self, MAX_PATH);
    if (!n || n >= MAX_PATH) return 1;
    wchar_t *slash = wcsrchr(self, L'\\');
    if (!slash) return 1;
    slash[1] = 0;
    if (_snwprintf(real, MAX_PATH, L"%lssteamwebhelper_real.exe", self) < 0) return 1;

    /* Never start ourselves: if steamwebhelper_real.exe is a copy of this program (Medium once put
     * one there), each copy would start the next, a thousand processes within a minute. Chromium's
     * own children inherit the variable, but they start steamwebhelper_real.exe, not this file. */
    if (GetEnvironmentVariableW(L"MEDIUM_SWH_WRAPPED", NULL, 0)) return 1;
    SetEnvironmentVariableW(L"MEDIUM_SWH_WRAPPED", L"1");

    const wchar_t *args = after_argv0(GetCommandLineW());
    size_t len = wcslen(real) + wcslen(args) + wcslen(EXTRA) + 8;
    wchar_t *cmd = HeapAlloc(GetProcessHeap(), 0, len * sizeof(wchar_t));
    if (!cmd) return 1;
    _snwprintf(cmd, len, L"\"%ls\" %ls%ls", real, args, EXTRA);

    /* The helper dies with this process (Steam ends the helper by its pid, which is ours). */
    HANDLE job = CreateJobObjectW(NULL, NULL);
    JOBOBJECT_EXTENDED_LIMIT_INFORMATION lim = {0};
    lim.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
    if (job) SetInformationJobObject(job, JobObjectExtendedLimitInformation, &lim, sizeof lim);

    STARTUPINFOW si = {sizeof si};
    PROCESS_INFORMATION pi;
    if (!CreateProcessW(real, cmd, NULL, NULL, TRUE, CREATE_SUSPENDED, NULL, NULL, &si, &pi)) return 1;
    if (job) AssignProcessToJobObject(job, pi.hProcess);
    ResumeThread(pi.hThread);
    WaitForSingleObject(pi.hProcess, INFINITE);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    return (int)code;
}
