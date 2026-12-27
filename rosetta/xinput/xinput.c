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
 * On the Android phone (build.sh --phone <folder>) it is all there is of XInput: see MEDIUM_PHONE.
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
#ifdef MEDIUM_PHONE
/* On the phone nothing lies behind this file: Medium's controller, on the screen or a real one, is the only one there is. */
static HMODULE load_real(void) { return NULL; }
#else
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
#endif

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

/* A phone with Medium's companion app. Medium keeps its state in a small file, which both sides map: what Medium writes
 * is there at once. It takes the first place no real controller has. `beat` rises while Medium is alive. */
#define PHONE_PATH L"C:\\medium\\controllers\\phone.state"
typedef struct {
    DWORD magic, on, beat, seq;   /* seq is odd while Medium writes */
    PAD pad;
    DWORD packet;
    WORD rumble_l, rumble_r;      /* written here, read by Medium */
    DWORD battery;
} PHONE;
static volatile PHONE *phone;
static DWORD phone_tried, beat_seen, beat_at, slot_at;
static BOOL beat_known, beating;   /* the first beat may be one that stopped long ago: only a second one says that Medium lives */
static int slot = -1;

static void open_phone(void) {
    HANDLE f, m;
    if (phone) return;
    f = CreateFileW(PHONE_PATH, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, NULL, OPEN_EXISTING, 0, NULL);
    if (f == INVALID_HANDLE_VALUE) return;
    if (GetFileSize(f, NULL) >= sizeof(PHONE) && (m = CreateFileMappingW(f, NULL, PAGE_READWRITE, 0, sizeof(PHONE), NULL))) {
        phone = MapViewOfFile(m, FILE_MAP_ALL_ACCESS, 0, 0, sizeof(PHONE));
        CloseHandle(m);
    }
    CloseHandle(f);
}

/* Whether the phone is player i. */
static BOOL is_phone(DWORD i) {
    DWORD now = GetTickCount();
    BOOL yes = FALSE;
    EnterCriticalSection(&cs);
    if (!phone && (!phone_tried || now - phone_tried > 2000)) { phone_tried = now ? now : 1; open_phone(); }
    if (phone && phone->magic == 0x4441504d) {
        if (!beat_known) { beat_known = TRUE; beat_seen = phone->beat; }
        if (phone->beat != beat_seen) { beat_seen = phone->beat; beat_at = now; beating = TRUE; }
        if (beating && now - beat_at > 2000) beating = FALSE;
        if (!phone->on || !beating) slot = -1;
        else {
            if (slot < 0 || now - slot_at > 2000) {
                STATE t;
                slot_at = now; slot = -1;
                for (int n = 0; n < 4 && slot < 0; n++) if (real_state(n, &t)) slot = n;
            }
            yes = slot == (int)i;
        }
    }
    LeaveCriticalSection(&cs);
    return yes;
}

static DWORD phone_state(STATE *s) {
    for (int n = 0; n < 100; n++) {
        DWORD a = phone->seq;
        if (a & 1) { YieldProcessor(); continue; }
        MemoryBarrier();
        s->pad = *(PAD *)&phone->pad; s->packet = phone->packet;
        MemoryBarrier();
        if (phone->seq == a) break;
    }
    /* The phone's own sticks rest at zero: a real controller's calibration is not for them. */
    BOOL c;
    EnterCriticalSection(&cs);
    refresh_map(); c = calibrated; calibrated = FALSE;
    remap(&s->pad);
    calibrated = c;
    LeaveCriticalSection(&cs);
    return 0;
}

DWORD WINAPI m_GetState(DWORD i, STATE *s) {
    DWORD r;
    if (s && is_phone(i)) { r = phone_state(s); s->pad.buttons &= ~0x0400; return r; }
    r = real_state(i, s); if (!r) remap(&s->pad); return r;
}
DWORD WINAPI m_GetStateEx(DWORD i, STATE *s) {
    DWORD r;
    if (s && is_phone(i)) return phone_state(s);
    r = real_state_ex(i, s); if (!r) remap(&s->pad); return r;
}
FORWARD(DWORD, real_set, "XInputSetState", (DWORD i, WORD *v), (i, v), NOPAD)
DWORD WINAPI m_SetState(DWORD i, WORD *v) {
    if (v && is_phone(i)) { phone->rumble_l = v[0]; phone->rumble_r = v[1]; return 0; }
    return real_set(i, v);
}
FORWARD(DWORD, real_caps, "XInputGetCapabilities", (DWORD i, DWORD f_, BYTE *c), (i, f_, c), NOPAD)
DWORD WINAPI m_GetCapabilities(DWORD i, DWORD f_, BYTE *c) {
    if (c && is_phone(i)) {   /* type, subtype, flags, gamepad, vibration: an Xbox controller with everything */
        PAD all = { 0xf3ff, 255, 255, -1, -1, -1, -1 };
        WORD v[2] = { 0xffff, 0xffff };
        c[0] = 1; c[1] = 1; c[2] = 1; c[3] = 0;
        memcpy(c + 4, &all, 12); memcpy(c + 16, v, 4);
        return 0;
    }
    return real_caps(i, f_, c);
}
FORWARD(DWORD, real_battery, "XInputGetBatteryInformation", (DWORD i, BYTE t, BYTE *b), (i, t, b), NOPAD)
DWORD WINAPI m_GetBatteryInformation(DWORD i, BYTE t, BYTE *b) {
    if (b && is_phone(i)) {
        DWORD n = phone->battery;
        b[0] = t ? 0 : n > 100 ? 255 : 3; b[1] = n > 100 ? 3 : n < 10 ? 0 : n < 30 ? 1 : n < 70 ? 2 : 3;
        return 0;
    }
    return real_battery(i, t, b);
}
FORWARD(DWORD, real_keystroke, "XInputGetKeystroke", (DWORD i, DWORD r, WORD *k), (i, r, k), NOPAD)

/* Menus often read buttons this way: VK_PAD_* codes, same button order as `names`. */
static const WORD keys[N] = { 0x5800, 0x5801, 0x5802, 0x5803, 0x5805, 0x5804, 0x5815, 0x5814, 0x5816, 0x5817,
                              0x5810, 0x5811, 0x5812, 0x5813, 0x5806, 0x5807 };

/* The phone's buttons as key strokes, one per call: down (1) and up (2). No repeats while held. */
static DWORD phone_keystroke(DWORD i, WORD *k) {
    static DWORD held;
    DWORD now = 0, change, r = ERROR_EMPTY;
    STATE s;
    if (!k) return ERROR_BAD_ARGUMENTS;
    phone_state(&s);
    for (int b = 0; b < LT; b++) if (s.pad.buttons & bits[b]) now |= 1u << b;
    if (s.pad.lt > PRESSED) now |= 1u << LT;
    if (s.pad.rt > PRESSED) now |= 1u << RT;
    EnterCriticalSection(&cs);
    change = now ^ held;
    for (int b = 0; b < N; b++) if (change & (1u << b)) {
        BOOL down = (now >> b) & 1;
        held ^= 1u << b;
        k[0] = keys[b]; k[1] = 0; k[2] = down ? 1 : 2; k[3] = (WORD)(i & 0xff);   /* VirtualKey, Unicode, Flags, UserIndex + HidCode */
        r = 0;
        break;
    }
    LeaveCriticalSection(&cs);
    return r;
}

DWORD WINAPI m_GetKeystroke(DWORD i, DWORD flags, WORD *k) {
    DWORD r;
    if (i < 4 && is_phone(i)) return phone_keystroke(i, k);
    if (i == 0xff) for (DWORD n = 0; n < 4; n++) if (is_phone(n)) {   /* "whoever pressed": the phone counts too */
        if (!phone_keystroke(n, k)) return 0;
        r = real_keystroke(i, flags, k);
        if (r) return ERROR_EMPTY;
        goto translate;
    }
    r = real_keystroke(i, flags, k);
    if (r) return r;
translate:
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
    if (!on && phone) { phone->rumble_l = phone->rumble_r = 0; }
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
    if (reason == DLL_PROCESS_DETACH && phone && slot >= 0) phone->rumble_l = phone->rumble_r = 0;
    return TRUE;
}
