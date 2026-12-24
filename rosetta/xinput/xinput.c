/*
 * xinput1_3.dll / xinput1_4.dll in front of Wine's own (Medium's Rosetta path): remaps controller
 * buttons per game. Works for every controller Wine offers through XInput.
 *
 * Medium keeps a copy of Wine's file next to this one as xinput1_x_wine.dll and passes every call on to
 * it. The copy lacks the "Wine builtin DLL" mark: Wine loads marked files by their internal name, which
 * would lead back here.
 * The mapping is C:\medium\controllers\<game exe>.map, one "from=to" per line with the names below;
 * no file = nothing changes. It is read again when it changes, so edits count while a game runs.
 *
 * Build: rosetta/xinput/build.sh (llvm-mingw, x86-64 and i386)
 */
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <math.h>

typedef struct { WORD buttons; BYTE lt, rt; SHORT lx, ly, rx, ry; } PAD;
typedef struct { DWORD packet; PAD pad; } STATE;

enum { N = 16, LT = 14, RT = 15 };
static const char *const names[N] = { "a", "b", "x", "y", "lb", "rb", "back", "start", "ls", "rs",
                                      "up", "down", "left", "right", "lt", "rt" };
static const WORD bits[N] = { 0x1000, 0x2000, 0x4000, 0x8000, 0x0100, 0x0200, 0x0020, 0x0010, 0x0040, 0x0080,
                              0x0001, 0x0002, 0x0004, 0x0008, 0, 0 };
#define PRESSED 30   /* XINPUT_GAMEPAD_TRIGGER_THRESHOLD */

static HMODULE self, real;
static CRITICAL_SECTION cs;
static int map[N];
static BOOL mapped;
static WCHAR map_path[MAX_PATH];
static FILETIME map_time;
static DWORD checked;

/* C:\\medium\\controllers\\sticks.cal, from Medium's calibration: rest x, rest y, quiet zone and reach of the
 * left and the right stick, in XInput's units. No file = the sticks stay as they are. */
#define CAL_PATH L"C:\\medium\\controllers\\sticks.cal"
static int cal[8];
static BOOL calibrated;
static FILETIME cal_time;

static void read_cal(void) {
    char text[128];
    DWORD n = 0;
    HANDLE f = CreateFileW(CAL_PATH, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
    calibrated = FALSE;
    if (f == INVALID_HANDLE_VALUE) return;
    if (!ReadFile(f, text, sizeof(text) - 1, &n, NULL)) n = 0;
    CloseHandle(f);
    text[n] = 0;
    calibrated = sscanf(text, "%d %d %d %d %d %d %d %d", cal, cal + 1, cal + 2, cal + 3, cal + 4, cal + 5, cal + 6, cal + 7) == 8
        && cal[3] - cal[2] > 8000 && cal[7] - cal[6] > 8000;
}

static SHORT clip(double v) { return v > 32767 ? 32767 : v < -32767 ? -32767 : (SHORT)v; }

static void fix_stick(SHORT *x, SHORT *y, const int *c) {
    double dx = *x - c[0], dy = *y - c[1], n = sqrt(dx * dx + dy * dy), k;
    if (n <= c[2]) { *x = *y = 0; return; }
    k = 32767.0 * (n - c[2]) / (c[3] - c[2]) / n;
    *x = clip(dx * k); *y = clip(dy * k);
}

static int index_of(const char *s) {
    for (int i = 0; i < N; i++) if (!strcmp(s, names[i])) return i;
    return -1;
}

static void read_map(void) {
    char text[1024], *line, *next;
    DWORD n = 0;
    HANDLE f = CreateFileW(map_path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
    for (int i = 0; i < N; i++) map[i] = i;
    mapped = FALSE;
    if (f == INVALID_HANDLE_VALUE) return;
    if (!ReadFile(f, text, sizeof(text) - 1, &n, NULL)) n = 0;
    CloseHandle(f);
    text[n] = 0;
    for (line = text; line && *line; line = next) {
        char *eq, *end = strpbrk(line, "\r\n");
        int from, to;
        next = end ? end + 1 : NULL;
        if (end) *end = 0;
        if (!(eq = strchr(line, '='))) continue;
        *eq = 0;
        from = index_of(line); to = index_of(eq + 1);
        if (from >= 0 && to >= 0 && from != to) { map[from] = to; mapped = TRUE; }
    }
}

/* Looks at the file's date at most every two seconds. */
static void refresh_map(void) {
    DWORD now = GetTickCount();
    WIN32_FILE_ATTRIBUTE_DATA a;
    FILETIME t = {0};
    if (checked && now - checked < 2000) return;
    checked = now ? now : 1;
    if (GetFileAttributesExW(map_path, GetFileExInfoStandard, &a)) t = a.ftLastWriteTime;
    if (CompareFileTime(&t, &map_time)) { map_time = t; read_map(); }
    t = (FILETIME){0};
    if (GetFileAttributesExW(CAL_PATH, GetFileExInfoStandard, &a)) t = a.ftLastWriteTime;
    if (CompareFileTime(&t, &cal_time)) { cal_time = t; read_cal(); }
}

static void remap(PAD *p) {
    BYTE in[N], out[N] = {0};
    EnterCriticalSection(&cs);
    refresh_map();
    if (mapped) {
        for (int i = 0; i < N; i++) in[i] = (p->buttons & bits[i]) ? 255 : 0;
        in[LT] = p->lt; in[RT] = p->rt;
        for (int i = 0; i < N; i++) if (in[i] > out[map[i]]) out[map[i]] = in[i];
        for (int i = 0; i < LT; i++) {
            if (out[i] > PRESSED) p->buttons |= bits[i]; else p->buttons &= ~bits[i];
        }
        p->lt = out[LT]; p->rt = out[RT];
    }
    if (calibrated) { fix_stick(&p->lx, &p->ly, cal); fix_stick(&p->rx, &p->ry, cal + 4); }
    LeaveCriticalSection(&cs);
}

/* Wine's own DLL: lib/wine/<arch>-windows/<name>_wine.dll, found through the folder Wine's loader names. */
static HMODULE load_real(void) {
    WCHAR dir[MAX_PATH], me[MAX_PATH], path[2 * MAX_PATH], *p = dir, *name;
    HMODULE h = real;
    if (h) return h;
    if (!GetEnvironmentVariableW(L"WINEDLLDIR0", dir, MAX_PATH)) return NULL;
    if (!wcsncmp(p, L"\\??\\", 4)) p += 4;
    if (!GetModuleFileNameW(self, me, MAX_PATH)) return NULL;
    name = wcsrchr(me, L'\\');
    name = name ? name + 1 : me;
    if (wcsrchr(name, L'.')) *wcsrchr(name, L'.') = 0;
    _snwprintf(path, 2 * MAX_PATH - 1, L"%ls\\%ls-windows\\%ls_wine.dll", p, sizeof(void *) == 8 ? L"x86_64" : L"i386", name);
    path[2 * MAX_PATH - 1] = 0;
    h = LoadLibraryW(path);
    if (h == self) h = NULL;
    real = h;
    return h;
}

static FARPROC fn(const char *name) { HMODULE h = load_real(); return h ? GetProcAddress(h, name) : NULL; }

#define FORWARD(ret, name, export, args, call, missing) \
    ret WINAPI name args { \
        static ret (WINAPI *f) args; \
        if (!f) f = (void *)fn(export); \
        return f ? f call : missing; \
    }
#define NOPAD ERROR_DEVICE_NOT_CONNECTED

FORWARD(DWORD, real_state, "XInputGetState", (DWORD i, STATE *s), (i, s), NOPAD)
FORWARD(DWORD, real_state_ex, (const char *)100, (DWORD i, STATE *s), (i, s), NOPAD)

DWORD WINAPI m_GetState(DWORD i, STATE *s) { DWORD r = real_state(i, s); if (!r) remap(&s->pad); return r; }
DWORD WINAPI m_GetStateEx(DWORD i, STATE *s) { DWORD r = real_state_ex(i, s); if (!r) remap(&s->pad); return r; }
FORWARD(DWORD, m_SetState, "XInputSetState", (DWORD i, void *v), (i, v), NOPAD)
FORWARD(DWORD, m_GetCapabilities, "XInputGetCapabilities", (DWORD i, DWORD f_, void *c), (i, f_, c), NOPAD)
FORWARD(DWORD, m_GetBatteryInformation, "XInputGetBatteryInformation", (DWORD i, BYTE t, void *b), (i, t, b), NOPAD)
FORWARD(DWORD, real_keystroke, "XInputGetKeystroke", (DWORD i, DWORD r, WORD *k), (i, r, k), NOPAD)

/* Menus often read buttons this way: VK_PAD_* codes, same button order as `names`. */
DWORD WINAPI m_GetKeystroke(DWORD i, DWORD flags, WORD *k) {
    static const WORD keys[N] = { 0x5800, 0x5801, 0x5802, 0x5803, 0x5805, 0x5804, 0x5815, 0x5814, 0x5816, 0x5817,
                                  0x5810, 0x5811, 0x5812, 0x5813, 0x5806, 0x5807 };
    DWORD r = real_keystroke(i, flags, k);
    if (r) return r;
    EnterCriticalSection(&cs);
    refresh_map();
    for (int b = 0; mapped && b < N; b++) if (k[0] == keys[b]) { k[0] = keys[map[b]]; break; }
    LeaveCriticalSection(&cs);
    return r;
}
FORWARD(DWORD, m_GetDSoundAudioDeviceGuids, "XInputGetDSoundAudioDeviceGuids", (DWORD i, GUID *r, GUID *c), (i, r, c), NOPAD)
FORWARD(DWORD, m_GetAudioDeviceIds, "XInputGetAudioDeviceIds", (DWORD i, WCHAR *r, UINT *rn, WCHAR *c, UINT *cn), (i, r, rn, c, cn), NOPAD)
FORWARD(DWORD, m_GetCapabilitiesEx, (const char *)108, (DWORD u, DWORD i, DWORD f_, void *c), (u, i, f_, c), NOPAD)
void WINAPI m_Enable(BOOL on) {
    static void (WINAPI *f)(BOOL);
    if (!f) f = (void *)fn("XInputEnable");
    if (f) f(on);
}

BOOL WINAPI DllMain(HINSTANCE inst, DWORD reason, void *reserved) {
    if (reason == DLL_PROCESS_ATTACH) {
        WCHAR exe[MAX_PATH], *name;
        self = inst;
        DisableThreadLibraryCalls(inst);
        InitializeCriticalSection(&cs);
        for (int i = 0; i < N; i++) map[i] = i;
        GetModuleFileNameW(NULL, exe, MAX_PATH);
        name = wcsrchr(exe, L'\\');
        _snwprintf(map_path, MAX_PATH - 1, L"C:\\medium\\controllers\\%ls.map", name ? name + 1 : exe);
    }
    return TRUE;
}
