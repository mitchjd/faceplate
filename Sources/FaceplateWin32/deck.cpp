// The deck window, the frame clock, the tray icon, menus and Open at Login.
#include "internal.h"
#include <windowsx.h>
#include <shellapi.h>
#include <shellscalingapi.h>
#include <dwmapi.h>
#include <math.h>

static const wchar_t *kDeckClass = L"Faceplate.Deck";
/// A hidden window that owns the tray icon and its menu. Menus need a window that can come to the
/// foreground, and the deck never activates.
static const wchar_t *kOwnerClass = L"Faceplate.Owner";
static const wchar_t *kRunKey = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";

enum {
    WM_NW_TRAY = WM_APP + 1,
    WM_NW_REOPEN = WM_APP + 2,
};

struct FPDeck {
    HWND hwnd = nullptr;
    HWND owner = nullptr;
    FPCallbacks callbacks = {};
    FPRenderer *renderer = nullptr;
    NOTIFYICONDATAW tray = {};
    HICON trayIcon = nullptr;
    int32_t fps = 60;
    bool clickThrough = false;
    bool modal = false;
};

static FPDeck *g_deck = nullptr;
static bool g_running = false;
static HANDLE g_timer = nullptr;
static double g_lastTick = 0, g_nextTick = 0;
static UINT g_taskbarCreated = 0;

// MARK: Clock

double fp_now(void) {
    static LARGE_INTEGER frequency = {};
    if (!frequency.QuadPart) QueryPerformanceFrequency(&frequency);
    LARGE_INTEGER now;
    QueryPerformanceCounter(&now);
    return (double)now.QuadPart / (double)frequency.QuadPart;
}

static void tick(void) {
    double now = fp_now();
    double dt = g_lastTick > 0 ? now - g_lastTick : 1.0 / 60;
    g_lastTick = now;
    if (g_deck && g_deck->callbacks.frame) g_deck->callbacks.frame(g_deck->callbacks.context, dt);
}

static int32_t frame_rate(void) { return g_deck && g_deck->fps > 0 ? g_deck->fps : 60; }

/// Arms the waitable timer for the next frame. Frames keep a steady pace instead of drifting by each frame's work.
static void schedule_tick(void) {
    double now = fp_now(), interval = 1.0 / frame_rate();
    g_nextTick += interval;
    if (g_nextTick < now) g_nextTick = now + interval;
    LARGE_INTEGER due;
    due.QuadPart = -(LONGLONG)((g_nextTick - now) * 1e7);
    if (due.QuadPart == 0) due.QuadPart = -1;
    SetWaitableTimer(g_timer, &due, 0, NULL, NULL, FALSE);
}

/// Moving, resizing and open menus run their own message loops, which never return to fp_run.
/// A plain timer keeps the deck moving meanwhile.
static void start_modal_clock(HWND hwnd) { SetTimer(hwnd, kModalTimer, (UINT)(1000 / frame_rate()), NULL); }
static void stop_modal_clock(HWND hwnd) { KillTimer(hwnd, kModalTimer); }

void fp_modal_clock_start(HWND hwnd) { start_modal_clock(hwnd); }
void fp_modal_clock_stop(HWND hwnd) { stop_modal_clock(hwnd); }
void fp_modal_tick(void) { tick(); }

// MARK: Monitors and scale

static double monitor_scale(HMONITOR monitor) {
    UINT dx = 96, dy = 96;
    if (FAILED(GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dx, &dy))) return 1;
    return dx / 96.0;
}

struct MonitorSearch { double x, y; HMONITOR found; };

static BOOL CALLBACK match_monitor(HMONITOR monitor, HDC, LPRECT rect, LPARAM param) {
    MonitorSearch *search = (MonitorSearch *)param;
    double s = monitor_scale(monitor);
    if (search->x >= rect->left / s && search->x < rect->right / s && search->y >= rect->top / s && search->y < rect->bottom / s) {
        search->found = monitor;
        return FALSE;
    }
    return TRUE;
}

static HMONITOR primary_monitor(void) { return MonitorFromPoint(POINT{0, 0}, MONITOR_DEFAULTTOPRIMARY); }

/// The monitor whose area, in its own device-independent pixels, holds the frame's centre.
static HMONITOR monitor_for(FPRect f) {
    MonitorSearch search = {f.x + f.width / 2, f.y + f.height / 2, nullptr};
    EnumDisplayMonitors(NULL, NULL, match_monitor, (LPARAM)&search);
    return search.found ? search.found : primary_monitor();
}

static FPRect to_dips(RECT r, double s) { return FPRect{r.left / s, r.top / s, (r.right - r.left) / s, (r.bottom - r.top) / s}; }

static FPRect work_area(HMONITOR monitor) {
    MONITORINFO info = {sizeof(info)};
    GetMonitorInfoW(monitor, &info);
    return to_dips(info.rcWork, monitor_scale(monitor));
}

FPRect fp_primary_work_area(void) { return work_area(primary_monitor()); }
FPRect fp_deck_work_area(FPDeck *deck) { return work_area(MonitorFromWindow(deck->hwnd, MONITOR_DEFAULTTONEAREST)); }
double fp_deck_scale(FPDeck *deck) { return GetDpiForWindow(deck->hwnd) / 96.0; }

FPRect fp_deck_frame(FPDeck *deck) {
    RECT r;
    GetWindowRect(deck->hwnd, &r);
    return to_dips(r, monitor_scale(MonitorFromWindow(deck->hwnd, MONITOR_DEFAULTTONEAREST)));
}

void fp_deck_set_frame(FPDeck *deck, FPRect f) {
    double s = monitor_scale(monitor_for(f));
    SetWindowPos(deck->hwnd, NULL, (int)lround(f.x * s), (int)lround(f.y * s), (int)lround(f.width * s),
                 (int)lround(f.height * s), SWP_NOZORDER | SWP_NOACTIVATE);
}

// MARK: Tray icon

static bool taskbar_is_light(void) {
    DWORD value = 0, size = sizeof(value);
    RegGetValueW(HKEY_CURRENT_USER, L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                 L"SystemUsesLightTheme", RRF_RT_REG_DWORD, NULL, &value, &size);
    return value != 0;
}

static uint32_t bgra(const float c[4], float alpha) {
    auto byte = [](float v) { return (uint32_t)lroundf(fminf(1, fmaxf(0, v)) * 255); };
    return byte(c[3] * alpha) << 24 | byte(c[0]) << 16 | byte(c[1]) << 8 | byte(c[2]);
}

/// Segmented columns, like the Mac's menu bar meter. Unlit segments stay faintly visible, so the icon keeps
/// its shape in silence. Columns share the square icon evenly.
static HICON meter_icon(int size, const int32_t *lit, const int32_t *peak, int32_t columns, int32_t rows,
                        const float litColor[4], const float peakColor[4]) {
    BITMAPV5HEADER header = {};
    header.bV5Size = sizeof(header);
    header.bV5Width = size;
    header.bV5Height = -size;
    header.bV5Planes = 1;
    header.bV5BitCount = 32;
    header.bV5Compression = BI_BITFIELDS;
    header.bV5RedMask = 0x00FF0000;
    header.bV5GreenMask = 0x0000FF00;
    header.bV5BlueMask = 0x000000FF;
    header.bV5AlphaMask = 0xFF000000;
    void *bits = nullptr;
    HDC screen = GetDC(NULL);
    HBITMAP color = CreateDIBSection(screen, (BITMAPINFO *)&header, DIB_RGB_COLORS, &bits, NULL, 0);
    ReleaseDC(NULL, screen);
    if (!color) return nullptr;
    uint32_t *pixels = (uint32_t *)bits;
    memset(pixels, 0, (size_t)size * size * 4);

    float unlitColor[4] = {1, 1, 1, 1};
    if (taskbar_is_light()) unlitColor[0] = unlitColor[1] = unlitColor[2] = 0;
    uint32_t unlit = bgra(unlitColor, 0.22f);
    for (int32_t c = 0; c < columns; c++) {
        int x0 = c * size / columns, x1 = (c + 1) * size / columns;
        if (x1 - x0 > 2) x1 -= 1;
        if (x1 <= x0) x1 = x0 + 1;
        for (int32_t r = 0; r < rows; r++) {
            int y1 = size - r * size / rows, y0 = size - (r + 1) * size / rows;
            if (y1 - y0 > 2) y0 += 1;
            uint32_t value = r == peak[c] ? bgra(peakColor, 1) : r < lit[c] ? bgra(litColor, 1) : unlit;
            for (int y = y0; y < y1; y++)
                for (int x = x0; x < x1 && x < size; x++) pixels[y * size + x] = value;
        }
    }

    // A 32-bit icon takes its shape from the alpha channel. The mask is still required, and empty.
    int maskStride = ((size + 15) / 16) * 2;
    void *maskBits = calloc((size_t)maskStride * size, 1);
    HBITMAP mask = CreateBitmap(size, size, 1, 1, maskBits);
    free(maskBits);
    ICONINFO info = {TRUE, 0, 0, mask, color};
    HICON icon = CreateIconIndirect(&info);
    DeleteObject(mask);
    DeleteObject(color);
    return icon;
}

static int tray_icon_size(FPDeck *deck) { return GetSystemMetricsForDpi(SM_CXSMICON, GetDpiForWindow(deck->owner)); }

static void set_tray_icon(FPDeck *deck, HICON icon) {
    if (!icon) return;
    deck->tray.hIcon = icon;
    deck->tray.uFlags = NIF_ICON;
    Shell_NotifyIconW(NIM_MODIFY, &deck->tray);
    if (deck->trayIcon) DestroyIcon(deck->trayIcon);
    deck->trayIcon = icon;
}

void fp_tray_show_meter(FPDeck *deck, const int32_t *lit, const int32_t *peak, int32_t columns, int32_t rows,
                        const float litColor[4], const float peakColor[4]) {
    if (columns <= 0 || rows <= 0) return;
    set_tray_icon(deck, meter_icon(tray_icon_size(deck), lit, peak, columns, rows, litColor, peakColor));
}

/// The plain icon: still bars in the taskbar's text color.
static HICON plain_icon(FPDeck *deck) {
    static const int32_t lit[] = {2, 4, 3, 5, 3}, none[] = {-1, -1, -1, -1, -1};
    float ink[4] = {1, 1, 1, 1};
    if (taskbar_is_light()) ink[0] = ink[1] = ink[2] = 0;
    return meter_icon(tray_icon_size(deck), lit, none, 5, 6, ink, ink);
}

void fp_tray_show_icon(FPDeck *deck) { set_tray_icon(deck, plain_icon(deck)); }

static void add_tray(FPDeck *deck) {
    NOTIFYICONDATAW &t = deck->tray;
    t.cbSize = sizeof(t);
    t.hWnd = deck->owner;
    t.uID = 1;
    t.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP | NIF_SHOWTIP;
    t.uCallbackMessage = WM_NW_TRAY;
    t.hIcon = deck->trayIcon;
    wcscpy_s(t.szTip, L"Faceplate");
    Shell_NotifyIconW(NIM_ADD, &t);
    t.uVersion = NOTIFYICON_VERSION_4;
    Shell_NotifyIconW(NIM_SETVERSION, &t);
}

// MARK: Windows

static void show_menu(FPDeck *deck) {
    if (deck->callbacks.menu) deck->callbacks.menu(deck->callbacks.context);
}

static LRESULT CALLBACK owner_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    FPDeck *deck = g_deck;
    if (deck && msg == g_taskbarCreated && g_taskbarCreated) {
        // Explorer restarted, and the tray icon went with it.
        add_tray(deck);
        return 0;
    }
    switch (msg) {
    case WM_NW_TRAY:
        switch (LOWORD(lp)) {
        case NIN_SELECT:
        case NIN_KEYSELECT:
        case WM_CONTEXTMENU:
            if (deck) show_menu(deck);
            return 0;
        }
        return 0;
    case WM_NW_REOPEN:
        if (deck && deck->callbacks.reopen) deck->callbacks.reopen(deck->callbacks.context);
        return 0;
    case WM_TIMER:
        if (wp == kModalTimer) tick();
        return 0;
    case WM_SETTINGCHANGE:
        // Light and dark taskbars need different unlit segments, so the plain icon is redrawn by the next frame.
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static LRESULT hit_test(FPDeck *deck, HWND hwnd, LPARAM lp) {
    if (deck->clickThrough) return HTTRANSPARENT;
    POINT p = {GET_X_LPARAM(lp), GET_Y_LPARAM(lp)};
    RECT r;
    GetWindowRect(hwnd, &r);
    int b = (int)(6 * GetDpiForWindow(hwnd) / 96.0);
    bool left = p.x < r.left + b, right = p.x >= r.right - b, top = p.y < r.top + b, bottom = p.y >= r.bottom - b;
    if (top && left) return HTTOPLEFT;
    if (top && right) return HTTOPRIGHT;
    if (bottom && left) return HTBOTTOMLEFT;
    if (bottom && right) return HTBOTTOMRIGHT;
    if (left) return HTLEFT;
    if (right) return HTRIGHT;
    if (top) return HTTOP;
    if (bottom) return HTBOTTOM;
    // Dragging anywhere else moves the window.
    return HTCAPTION;
}

static LRESULT CALLBACK deck_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    FPDeck *deck = g_deck;
    if (!deck) return DefWindowProcW(hwnd, msg, wp, lp);
    switch (msg) {
    case WM_NCCALCSIZE:
        // The whole window is content: no frame or title bar, but the sizing border still works.
        if (wp) return 0;
        break;
    case WM_NCHITTEST:
        return hit_test(deck, hwnd, lp);
    case WM_NCLBUTTONDBLCLK:
        return 0;  // A double click on the caption would maximize.
    case WM_NCRBUTTONUP:
        show_menu(deck);
        return 0;
    case WM_CONTEXTMENU:
        return 0;
    case WM_MOUSEACTIVATE:
        return MA_NOACTIVATE;
    case WM_GETMINMAXINFO: {
        double s = GetDpiForWindow(hwnd) / 96.0;
        MINMAXINFO *info = (MINMAXINFO *)lp;
        info->ptMinTrackSize.x = (LONG)(80 * s);
        info->ptMinTrackSize.y = (LONG)(80 * s);
        return 0;
    }
    case WM_ENTERSIZEMOVE:
        deck->modal = true;
        start_modal_clock(hwnd);
        return 0;
    case WM_EXITSIZEMOVE:
        stop_modal_clock(hwnd);
        deck->modal = false;
        if (deck->callbacks.moved) deck->callbacks.moved(deck->callbacks.context);
        return 0;
    case WM_TIMER:
        if (wp == kModalTimer) tick();
        return 0;
    case WM_DPICHANGED: {
        RECT *r = (RECT *)lp;
        SetWindowPos(hwnd, NULL, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
        return 0;
    }
    case WM_SYSCOMMAND:
        if ((wp & 0xFFF0) == SC_MAXIMIZE || (wp & 0xFFF0) == SC_KEYMENU) return 0;
        break;
    case WM_CLOSE:
        return 0;  // Quit from the menu. Alt+F4 shouldn't close a floating display.
    case WM_PAINT:
        ValidateRect(hwnd, NULL);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int32_t fp_init(void) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    CoInitializeEx(NULL, COINIT_APARTMENTTHREADED);

    // One Faceplate at a time. Launching it again brings the running one's deck back.
    CreateMutexW(NULL, TRUE, L"Local\\Faceplate.SingleInstance");
    if (GetLastError() == ERROR_ALREADY_EXISTS) {
        HWND other = FindWindowW(kOwnerClass, NULL);
        if (other) PostMessageW(other, WM_NW_REOPEN, 0, 0);
        return 0;
    }

    HINSTANCE instance = GetModuleHandleW(NULL);
    WNDCLASSEXW deckClass = {sizeof(deckClass)};
    deckClass.lpfnWndProc = deck_proc;
    deckClass.hInstance = instance;
    deckClass.hCursor = LoadCursorW(NULL, IDC_ARROW);
    // The app icon, from the resource scripts/package-windows.ps1 links in. A plain build has none: NULL then.
    deckClass.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(1));
    deckClass.lpszClassName = kDeckClass;
    RegisterClassExW(&deckClass);

    WNDCLASSEXW ownerClass = {sizeof(ownerClass)};
    ownerClass.lpfnWndProc = owner_proc;
    ownerClass.hInstance = instance;
    ownerClass.lpszClassName = kOwnerClass;
    RegisterClassExW(&ownerClass);

    g_taskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");
    return 1;
}

FPDeck *fp_deck_create(FPRect frame, FPCallbacks callbacks, char *error, int32_t errorLength) {
    FPDeck *deck = new FPDeck();
    deck->callbacks = callbacks;
    g_deck = deck;
    HINSTANCE instance = GetModuleHandleW(NULL);

    deck->owner = CreateWindowExW(WS_EX_TOOLWINDOW, kOwnerClass, L"Faceplate", WS_POPUP, 0, 0, 0, 0, NULL, NULL, instance, NULL);

    double s = monitor_scale(monitor_for(frame));
    // No taskbar button, never takes focus, and drawn by DirectComposition with per-pixel alpha.
    DWORD exStyle = WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_NOREDIRECTIONBITMAP;
    deck->hwnd = CreateWindowExW(exStyle, kDeckClass, L"Faceplate", WS_POPUP | WS_THICKFRAME, (int)lround(frame.x * s),
                                 (int)lround(frame.y * s), (int)lround(frame.width * s), (int)lround(frame.height * s),
                                 NULL, NULL, instance, NULL);
    if (!deck->hwnd || !deck->owner) {
        fp_error(error, errorLength, "Couldn't create the deck window", HRESULT_FROM_WIN32(GetLastError()));
        g_deck = nullptr;
        delete deck;
        return nullptr;
    }

    // No frame shadow or rounded corners: the deck draws its own shape.
    DWMNCRENDERINGPOLICY policy = DWMNCRP_DISABLED;
    DwmSetWindowAttribute(deck->hwnd, DWMWA_NCRENDERING_POLICY, &policy, sizeof(policy));
    DWORD corners = 1;  // DWMWCP_DONOTROUND, Windows 11
    DwmSetWindowAttribute(deck->hwnd, 33 /* DWMWA_WINDOW_CORNER_PREFERENCE */, &corners, sizeof(corners));
    SetWindowPos(deck->hwnd, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);

    deck->renderer = fp_renderer_create(deck->hwnd, error, errorLength);
    if (!deck->renderer) {
        DestroyWindow(deck->hwnd);
        DestroyWindow(deck->owner);
        g_deck = nullptr;
        delete deck;
        return nullptr;
    }

    deck->trayIcon = plain_icon(deck);
    add_tray(deck);
    return deck;
}

void fp_deck_set_visible(FPDeck *deck, int32_t visible) {
    if ((IsWindowVisible(deck->hwnd) != 0) == (visible != 0)) return;
    ShowWindow(deck->hwnd, visible ? SW_SHOWNOACTIVATE : SW_HIDE);
}

void fp_deck_set_topmost(FPDeck *deck, int32_t topmost) {
    SetWindowPos(deck->hwnd, topmost ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
}

/// Clicks reach the windows underneath only when the deck is layered and transparent to the mouse.
void fp_deck_set_click_through(FPDeck *deck, int32_t clickThrough) {
    if (deck->clickThrough == (clickThrough != 0)) return;
    deck->clickThrough = clickThrough != 0;
    LONG_PTR ex = GetWindowLongPtrW(deck->hwnd, GWL_EXSTYLE);
    ex = clickThrough ? (ex | WS_EX_LAYERED | WS_EX_TRANSPARENT) : (ex & ~(LONG_PTR)(WS_EX_LAYERED | WS_EX_TRANSPARENT));
    SetWindowLongPtrW(deck->hwnd, GWL_EXSTYLE, ex);
    if (clickThrough) SetLayeredWindowAttributes(deck->hwnd, 0, 255, LWA_ALPHA);
    SetWindowPos(deck->hwnd, NULL, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE | SWP_FRAMECHANGED);
}

void fp_deck_set_frame_rate(FPDeck *deck, int32_t fps) {
    if (fps <= 0 || fps == deck->fps) return;
    deck->fps = fps;
    if (deck->modal) start_modal_clock(deck->hwnd);
}

// MARK: Frames

int32_t fp_frame_begin(FPDeck *deck) { return fp_renderer_begin(deck->renderer); }
void fp_frame_cells(FPDeck *deck, FPViewport viewport, const FPCell *cells, int32_t count, FPCellStyle style) {
    fp_renderer_cells(deck->renderer, viewport, cells, count, style);
}
void fp_frame_labels(FPDeck *deck, FPViewport viewport, const char *texts, const double *positions, int32_t count,
                     const float color[4], int32_t orientation) {
    fp_renderer_labels(deck->renderer, viewport, texts, positions, count, color, orientation);
}
void fp_frame_end(FPDeck *deck, FPPost post) { fp_renderer_end(deck->renderer, post); }

// MARK: Run loop

void fp_run(void) {
    g_timer = CreateWaitableTimerExW(NULL, NULL, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS);
    if (!g_timer) g_timer = CreateWaitableTimerW(NULL, FALSE, NULL);
    g_running = true;
    g_nextTick = fp_now();
    schedule_tick();
    while (g_running) {
        DWORD r = MsgWaitForMultipleObjectsEx(1, &g_timer, INFINITE, QS_ALLINPUT, MWMO_INPUTAVAILABLE);
        if (r == WAIT_OBJECT_0) {
            tick();
            schedule_tick();
        }
        MSG msg;
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) {
            if (msg.message == WM_QUIT) {
                g_running = false;
                break;
            }
            if (fp_settings_dialog_message(&msg)) continue;
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    }
    if (g_deck) Shell_NotifyIconW(NIM_DELETE, &g_deck->tray);
}

void fp_quit(void) {
    if (g_deck) Shell_NotifyIconW(NIM_DELETE, &g_deck->tray);
    // An open menu runs its own loop, which would swallow the quit.
    EndMenu();
    PostQuitMessage(0);
}

static void message_box(const char *title, const char *text, UINT icon) {
    wchar_t *t = fp_widen(title), *m = fp_widen(text);
    MessageBoxW(NULL, m, t, MB_OK | icon | MB_SETFOREGROUND);
    free(t);
    free(m);
}

void fp_alert(const char *title, const char *text) { message_box(title, text, MB_ICONWARNING); }
void fp_inform(const char *title, const char *text) { message_box(title, text, MB_ICONINFORMATION); }

// MARK: Menus

void *fp_menu_create(void) { return CreatePopupMenu(); }

void fp_menu_item(void *menu, int32_t id, const char *title, int32_t flags) {
    wchar_t *w = fp_widen(title);
    UINT f = MF_STRING;
    if (flags & FP_CHECKED) f |= MF_CHECKED;
    if (flags & FP_DISABLED) f |= MF_GRAYED;
    AppendMenuW((HMENU)menu, f, (UINT_PTR)id, w);
    free(w);
    if (flags & FP_RADIO) {
        MENUITEMINFOW info = {sizeof(info)};
        info.fMask = MIIM_FTYPE;
        info.fType = MFT_STRING | MFT_RADIOCHECK;
        SetMenuItemInfoW((HMENU)menu, (UINT)id, FALSE, &info);
    }
}

void fp_menu_separator(void *menu) { AppendMenuW((HMENU)menu, MF_SEPARATOR, 0, NULL); }

void fp_menu_submenu(void *menu, const char *title, void *submenu) {
    wchar_t *w = fp_widen(title);
    AppendMenuW((HMENU)menu, MF_STRING | MF_POPUP, (UINT_PTR)submenu, w);
    free(w);
}

int32_t fp_menu_popup(FPDeck *deck, void *menu) {
    POINT p;
    GetCursorPos(&p);
    // Without this the menu stays open after clicking elsewhere.
    SetForegroundWindow(deck->owner);
    start_modal_clock(deck->owner);
    UINT align = GetSystemMetrics(SM_MENUDROPALIGNMENT) ? TPM_RIGHTALIGN : TPM_LEFTALIGN;
    int32_t id = (int32_t)TrackPopupMenuEx((HMENU)menu, TPM_RETURNCMD | TPM_RIGHTBUTTON | TPM_NONOTIFY | align, p.x, p.y,
                                           deck->owner, NULL);
    stop_modal_clock(deck->owner);
    PostMessageW(deck->owner, WM_NULL, 0, 0);
    DestroyMenu((HMENU)menu);
    return id;
}

// MARK: Open at Login

int32_t fp_login_item_enabled(void) {
    return RegGetValueW(HKEY_CURRENT_USER, kRunKey, L"Faceplate", RRF_RT_REG_SZ, NULL, NULL, NULL) == ERROR_SUCCESS;
}

int32_t fp_login_item_take_over_legacy(void) {
    // Before the rename the entry was called NeonDeck, and it starts the old exe.
    if (RegGetValueW(HKEY_CURRENT_USER, kRunKey, L"NeonDeck", RRF_RT_REG_SZ, NULL, NULL, NULL) != ERROR_SUCCESS) return 0;
    RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, L"NeonDeck");
    return fp_login_item_set(1);
}

int32_t fp_login_item_set(int32_t enabled) {
    if (!enabled) {
        LSTATUS status = RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, L"Faceplate");
        return status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND;
    }
    wchar_t path[MAX_PATH];
    DWORD n = GetModuleFileNameW(NULL, path, MAX_PATH);
    if (n == 0 || n >= MAX_PATH) return 0;
    wchar_t command[MAX_PATH + 3];
    _snwprintf_s(command, MAX_PATH + 3, _TRUNCATE, L"\"%s\"", path);
    return RegSetKeyValueW(HKEY_CURRENT_USER, kRunKey, L"Faceplate", REG_SZ, command,
                           (DWORD)((wcslen(command) + 1) * sizeof(wchar_t))) == ERROR_SUCCESS;
}
