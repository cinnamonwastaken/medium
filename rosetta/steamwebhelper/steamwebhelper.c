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
 * It also keeps Steam's "Launching..." window out of sight while Medium shows its own: Medium writes that
 * window's title in Steam's languages to C:\\medium\\hush.txt when it starts a game, and takes the file away when
 * the game runs or the start takes long. Only a window with exactly such a title that belongs to Steam is
 * hidden; everything Steam asks (cloud saves, terms, launch options) has a title of its own and stays. A window
 * still there when the file goes is shown again.
 *
 * Build: x86_64-w64-mingw32-clang -O2 -municode -mwindows -o steamwebhelper.exe steamwebhelper.c
 */
#include <windows.h>
#include <string.h>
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

#define HUSH L"C:\\medium\\hush.txt"
#define MOST_TITLES 48
#define MOST_WINDOWS 8

static wchar_t titles[MOST_TITLES][80];
static int title_count;
static FILETIME hush_read;
static struct { HWND window; LONG_PTR style; } hidden[MOST_WINDOWS];
static int hidden_count;

/* TRUE while Medium wants quiet. A file older than five minutes is left over from a Medium that crashed. */
static BOOL hush_wanted(void) {
    WIN32_FILE_ATTRIBUTE_DATA d;
    FILETIME now;
    ULARGE_INTEGER a, b;
    if (!GetFileAttributesExW(HUSH, GetFileExInfoStandard, &d)) return FALSE;
    GetSystemTimeAsFileTime(&now);
    a.LowPart = now.dwLowDateTime; a.HighPart = now.dwHighDateTime;
    b.LowPart = d.ftLastWriteTime.dwLowDateTime; b.HighPart = d.ftLastWriteTime.dwHighDateTime;
    if (a.QuadPart > b.QuadPart && a.QuadPart - b.QuadPart > 300ull * 10000000) return FALSE;
    if (!CompareFileTime(&d.ftLastWriteTime, &hush_read)) return title_count > 0;

    static char text[8192];
    DWORD len = 0;
    HANDLE f = CreateFileW(HUSH, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return FALSE;
    BOOL ok = ReadFile(f, text, sizeof text - 1, &len, NULL);
    CloseHandle(f);
    if (!ok) return FALSE;
    text[len] = 0;
    title_count = 0;
    for (char *line = text; *line && title_count < MOST_TITLES;) {
        char *end = strchr(line, '\n');
        int n = end ? (int)(end - line) : (int)strlen(line);
        int w = n ? MultiByteToWideChar(CP_UTF8, 0, line, n, titles[title_count], 79) : 0;
        if (w > 0) titles[title_count++][w] = 0;
        if (!end) break;
        line = end + 1;
    }
    hush_read = d.ftLastWriteTime;
    return title_count > 0;
}

static BOOL is_steams(HWND window) {
    static const wchar_t *const names[] = { L"steam.exe", L"steamwebhelper.exe", L"steamwebhelper_real.exe" };
    wchar_t path[MAX_PATH];
    DWORD pid = 0, len = MAX_PATH;
    GetWindowThreadProcessId(window, &pid);
    HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!p) return FALSE;
    BOOL ok = QueryFullProcessImageNameW(p, 0, path, &len);
    CloseHandle(p);
    if (!ok) return FALSE;
    const wchar_t *name = wcsrchr(path, L'\\');
    name = name ? name + 1 : path;
    for (int i = 0; i < 3; i++) if (!_wcsicmp(name, names[i])) return TRUE;
    return FALSE;
}

static void hush(void) {
    for (int i = 0; i < title_count; i++)
        for (HWND w = NULL; (w = FindWindowExW(NULL, w, NULL, titles[i]));) {
            int known = 0;
            while (known < hidden_count && hidden[known].window != w) known++;
            if (known == hidden_count) {
                if (hidden_count == MOST_WINDOWS || !is_steams(w)) continue;
                /* See-through first: it may not be on the screen yet, and then never flashes up. */
                hidden[hidden_count].window = w;
                hidden[hidden_count++].style = GetWindowLongPtrW(w, GWL_EXSTYLE);
                SetWindowLongPtrW(w, GWL_EXSTYLE, hidden[known].style | WS_EX_LAYERED);
                SetLayeredWindowAttributes(w, 0, 0, LWA_ALPHA);
            }
            if (IsWindowVisible(w)) ShowWindowAsync(w, SW_HIDE);
        }
}

static void unhush(void) {
    for (int i = 0; i < hidden_count; i++) {
        HWND w = hidden[i].window;
        if (!IsWindow(w)) continue;
        SetLayeredWindowAttributes(w, 0, 255, LWA_ALPHA);
        SetWindowLongPtrW(w, GWL_EXSTYLE, hidden[i].style);
        ShowWindowAsync(w, SW_SHOWNA);
    }
    hidden_count = 0;
}

/* Waits for the helper to end. At rest it looks for Medium's file about three times a second. */
static void wait_for(HANDLE process) {
    BOOL quiet = FALSE;
    int looks = 0;
    while (WaitForSingleObject(process, quiet ? 20 : 300) == WAIT_TIMEOUT) {
        if (!quiet || ++looks >= 15) {
            looks = 0;
            BOOL wanted = hush_wanted();
            if (quiet && !wanted) unhush();
            quiet = wanted;
        }
        if (quiet) hush();
    }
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
    wait_for(pi.hProcess);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    return (int)code;
}
