// The settings window: a tab per page, and under it a scrolling page of rows. Swift describes the rows from
// FaceplateCore's SettingsLayout; this file only creates the Win32 controls, lays them out and reports changes.
#include "internal.h"
#include <commctrl.h>
#include <windowsx.h>
#include <shellscalingapi.h>

// No C++ standard library here: the Swift toolchain's clang is older than the one Visual Studio's library
// requires. Rows live in a plain array, and their text in strings from fp_widen.

static const wchar_t *kSettingsClass = L"Faceplate.Settings";
static const wchar_t *kPageClass = L"Faceplate.SettingsPage";

enum {
    /// A control changed. Posted, so Swift never rebuilds a page inside the control's own notification.
    WM_FP_CHANGED = WM_APP + 10,
    WM_FP_PAGE = WM_APP + 11,
    WM_FP_ACTIVATED = WM_APP + 12,
};

enum RowKind { kHeading, kNote, kCheckbox, kChoice, kSlider, kButtons };

enum { kMaxButtons = 8, kMaxLines = 256 };

struct Row {
    RowKind kind;
    int32_t control;
    /// From fp_widen, freed when the page is rebuilt.
    wchar_t *title, *detail;
    HWND label, detailLabel, main, value;
    HWND buttons[kMaxButtons];
    int buttonCount;
    int32_t lastValue;
};

struct FPSettings {
    HWND hwnd = nullptr, tabs = nullptr, page = nullptr;
    FPSettingsCallbacks callbacks = {};
    Row *rows = nullptr;
    int rowCount = 0, rowCapacity = 0;
    /// `quiet` is the smaller font for details and notes.
    HFONT font = nullptr, bold = nullptr, quiet = nullptr;
    int scroll = 0, contentHeight = 0;
    /// Which row and which of its windows had the focus before a rebuild, so it can go back there.
    int focusRow = -1, focusPart = -1;
};

static FPSettings *g_settings = nullptr;

static bool empty(const wchar_t *text) { return !text || !text[0]; }

/// Splits a newline-separated list in place. Returns how many lines `out` holds.
static int split_lines(wchar_t *all, wchar_t **out, int max) {
    int count = 0;
    wchar_t *start = all;
    for (wchar_t *c = all;; c++) {
        if (*c == L'\n' || *c == 0) {
            bool end = *c == 0;
            if (end && c == start && count > 0) break;
            *c = 0;
            if (count < max && !(end && c == all)) out[count++] = start;
            if (end) break;
            start = c + 1;
        }
    }
    return count;
}

/// A new row at the end of the page, zeroed.
static Row *add_row(FPSettings *s, RowKind kind) {
    if (s->rowCount == s->rowCapacity) {
        int capacity = s->rowCapacity ? s->rowCapacity * 2 : 32;
        Row *grown = (Row *)realloc(s->rows, sizeof(Row) * capacity);
        if (!grown) return nullptr;
        s->rows = grown;
        s->rowCapacity = capacity;
    }
    Row *row = &s->rows[s->rowCount++];
    memset(row, 0, sizeof(Row));
    row->kind = kind;
    row->lastValue = -1;
    return row;
}

static double scale_of(HWND hwnd) { return GetDpiForWindow(hwnd) / 96.0; }
static int px(HWND hwnd, double dips) { return (int)(dips * scale_of(hwnd) + 0.5); }

// MARK: Fonts

static void make_fonts(FPSettings *s) {
    UINT dpi = GetDpiForWindow(s->hwnd);
    NONCLIENTMETRICSW metrics = {sizeof(metrics)};
    SystemParametersInfoForDpi(SPI_GETNONCLIENTMETRICS, sizeof(metrics), &metrics, 0, dpi);
    LOGFONTW base = metrics.lfMessageFont;
    if (s->font) DeleteObject(s->font);
    if (s->bold) DeleteObject(s->bold);
    if (s->quiet) DeleteObject(s->quiet);
    s->font = CreateFontIndirectW(&base);
    LOGFONTW bold = base;
    bold.lfWeight = FW_SEMIBOLD;
    bold.lfHeight = base.lfHeight * 11 / 10;
    s->bold = CreateFontIndirectW(&bold);
    LOGFONTW quiet = base;
    quiet.lfHeight = base.lfHeight * 9 / 10;
    s->quiet = CreateFontIndirectW(&quiet);
}

/// The height `text` takes in `font`, wrapped to `width` pixels.
static int text_height(HWND hwnd, HFONT font, const wchar_t *text, int width) {
    if (empty(text)) return 0;
    HDC dc = GetDC(hwnd);
    HGDIOBJ old = SelectObject(dc, font);
    RECT r = {0, 0, width, 0};
    DrawTextW(dc, text, -1, &r, DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX);
    SelectObject(dc, old);
    ReleaseDC(hwnd, dc);
    return r.bottom - r.top;
}

static int text_width(HWND hwnd, HFONT font, const wchar_t *text) {
    HDC dc = GetDC(hwnd);
    HGDIOBJ old = SelectObject(dc, font);
    SIZE size = {};
    GetTextExtentPoint32W(dc, text, (int)wcslen(text), &size);
    SelectObject(dc, old);
    ReleaseDC(hwnd, dc);
    return size.cx;
}

// MARK: Layout

static void place(HWND w, int x, int y, int width, int height) {
    if (w) SetWindowPos(w, NULL, x, y, width, height, SWP_NOZORDER | SWP_NOACTIVATE);
}

/// Puts every row in place from the top, offset by the scroll position, and sizes the scroll bar.
static void layout(FPSettings *s) {
    HWND p = s->page;
    RECT client;
    GetClientRect(p, &client);
    int m = px(p, 20), right = client.right - m, gap = px(p, 12), controlWidth = px(p, 230);
    int labelWidth = right - m - controlWidth - gap;
    if (labelWidth < px(p, 120)) labelWidth = px(p, 120);
    int controlX = right - controlWidth;
    int y = px(p, 14) - s->scroll;
    bool first = true;
    for (int i = 0; i < s->rowCount; i++) {
        Row &row = s->rows[i];
        switch (row.kind) {
        case kHeading: {
            if (!first) y += px(p, 16);
            int h = text_height(p, s->bold, row.title, right - m);
            place(row.label, m, y, right - m, h);
            y += h + px(p, 8);
            break;
        }
        case kNote: {
            int h = text_height(p, s->quiet, row.title, right - m);
            place(row.label, m, y, right - m, h);
            y += h + px(p, 12);
            break;
        }
        case kCheckbox: {
            int h = text_height(p, s->font, row.title, right - m - px(p, 24)) + px(p, 6);
            place(row.main, m, y, right - m, h);
            y += h;
            if (row.detailLabel) {
                int indent = px(p, 20), dh = text_height(p, s->quiet, row.detail, right - m - indent);
                place(row.detailLabel, m + indent, y, right - m - indent, dh);
                y += dh;
            }
            y += px(p, 10);
            break;
        }
        case kChoice:
        case kSlider:
        case kButtons: {
            int lh = text_height(p, s->font, row.title, labelWidth);
            int dh = text_height(p, s->quiet, row.detail, labelWidth);
            place(row.label, m, y + px(p, 3), labelWidth, lh);
            place(row.detailLabel, m, y + px(p, 3) + lh + px(p, 2), labelWidth, dh);
            int leftHeight = px(p, 3) + lh + (dh ? px(p, 2) + dh : 0);
            int controlHeight = px(p, 26);
            if (row.kind == kChoice) {
                // A drop-down list's height is its open list's. The closed box takes its height from the font.
                place(row.main, controlX, y, controlWidth, px(p, 320));
                RECT r;
                GetWindowRect(row.main, &r);
                controlHeight = r.bottom - r.top;
            } else if (row.kind == kSlider) {
                int valueWidth = px(p, 48);
                place(row.main, controlX, y, controlWidth - valueWidth, controlHeight);
                place(row.value, right - valueWidth, y + px(p, 4), valueWidth, controlHeight - px(p, 4));
            } else {
                // Buttons sit at the right, and a wide row of them reaches into the label column.
                int total = 0, widths[kMaxButtons];
                for (int b = 0; b < row.buttonCount; b++) {
                    wchar_t text[256];
                    GetWindowTextW(row.buttons[b], text, 256);
                    int w = text_width(p, s->font, text) + px(p, 28);
                    if (w < px(p, 88)) w = px(p, 88);
                    widths[b] = w;
                    total += w + (total ? px(p, 8) : 0);
                }
                int x = right - total;
                for (int b = 0; b < row.buttonCount; b++) {
                    place(row.buttons[b], x, y, widths[b], controlHeight);
                    x += widths[b] + px(p, 8);
                }
            }
            y += (leftHeight > controlHeight ? leftHeight : controlHeight) + px(p, 12);
            break;
        }
        }
        first = false;
    }
    s->contentHeight = y + s->scroll + px(p, 12);

    SCROLLINFO info = {sizeof(info)};
    info.fMask = SIF_RANGE | SIF_PAGE | SIF_POS;
    info.nMin = 0;
    info.nMax = s->contentHeight - 1;
    info.nPage = (UINT)client.bottom;
    info.nPos = s->scroll;
    SetScrollInfo(p, SB_VERT, &info, TRUE);
    InvalidateRect(p, NULL, TRUE);
}

static int max_scroll(FPSettings *s) {
    RECT client;
    GetClientRect(s->page, &client);
    int most = s->contentHeight - client.bottom;
    return most > 0 ? most : 0;
}

static void scroll_to(FPSettings *s, int position) {
    if (position > max_scroll(s)) position = max_scroll(s);
    if (position < 0) position = 0;
    if (position == s->scroll) return;
    s->scroll = position;
    layout(s);
}

/// The tab control fills the window, and the page sits in its display area.
static void layout_window(FPSettings *s) {
    RECT client;
    GetClientRect(s->hwnd, &client);
    int m = px(s->hwnd, 10);
    RECT tabs = {m, m, client.right - m, client.bottom - m};
    SetWindowPos(s->tabs, NULL, tabs.left, tabs.top, tabs.right - tabs.left, tabs.bottom - tabs.top, SWP_NOZORDER | SWP_NOACTIVATE);
    RECT area = {0, 0, tabs.right - tabs.left, tabs.bottom - tabs.top};
    TabCtrl_AdjustRect(s->tabs, FALSE, &area);
    SetWindowPos(s->page, HWND_TOP, tabs.left + area.left, tabs.top + area.top, area.right - area.left,
                 area.bottom - area.top, SWP_NOACTIVATE);
    layout(s);
    if (s->scroll > max_scroll(s)) scroll_to(s, max_scroll(s));
}

static void apply_fonts(FPSettings *s) {
    SendMessageW(s->tabs, WM_SETFONT, (WPARAM)s->font, TRUE);
    for (int i = 0; i < s->rowCount; i++) {
        Row &row = s->rows[i];
        HFONT labelFont = row.kind == kHeading ? s->bold : row.kind == kNote ? s->quiet : s->font;
        if (row.label) SendMessageW(row.label, WM_SETFONT, (WPARAM)labelFont, TRUE);
        if (row.detailLabel) SendMessageW(row.detailLabel, WM_SETFONT, (WPARAM)s->quiet, TRUE);
        if (row.main) SendMessageW(row.main, WM_SETFONT, (WPARAM)s->font, TRUE);
        if (row.value) SendMessageW(row.value, WM_SETFONT, (WPARAM)s->font, TRUE);
        for (int b = 0; b < row.buttonCount; b++) SendMessageW(row.buttons[b], WM_SETFONT, (WPARAM)s->font, TRUE);
    }
}

// MARK: Window procedures

static Row *row_for(FPSettings *s, HWND control, int *part) {
    for (int i = 0; i < s->rowCount; i++) {
        Row &row = s->rows[i];
        if (row.main == control) { *part = 0; return &row; }
        for (int b = 0; b < row.buttonCount; b++)
            if (row.buttons[b] == control) { *part = b; return &row; }
    }
    return nullptr;
}

static void report(FPSettings *s, Row *row, int32_t value) {
    if (row->kind != kButtons && value == row->lastValue) return;
    row->lastValue = value;
    PostMessageW(s->hwnd, WM_FP_CHANGED, (WPARAM)row->control, (LPARAM)value);
}

static LRESULT CALLBACK page_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    FPSettings *s = g_settings;
    if (!s || s->page != hwnd) return DefWindowProcW(hwnd, msg, wp, lp);
    switch (msg) {
    case WM_COMMAND: {
        int part = 0;
        Row *row = row_for(s, (HWND)lp, &part);
        if (!row) break;
        if (row->kind == kCheckbox && HIWORD(wp) == BN_CLICKED)
            report(s, row, Button_GetCheck(row->main) == BST_CHECKED ? 1 : 0);
        else if (row->kind == kChoice && HIWORD(wp) == CBN_SELCHANGE)
            report(s, row, (int32_t)SendMessageW(row->main, CB_GETCURSEL, 0, 0));
        else if (row->kind == kButtons && HIWORD(wp) == BN_CLICKED)
            report(s, row, part);
        return 0;
    }
    case WM_HSCROLL: {
        int part = 0;
        Row *row = row_for(s, (HWND)lp, &part);
        if (row && row->kind == kSlider) report(s, row, (int32_t)SendMessageW(row->main, TBM_GETPOS, 0, 0));
        return 0;
    }
    case WM_VSCROLL: {
        SCROLLINFO info = {sizeof(info)};
        info.fMask = SIF_ALL;
        GetScrollInfo(hwnd, SB_VERT, &info);
        int line = px(hwnd, 30), position = s->scroll;
        switch (LOWORD(wp)) {
        case SB_LINEUP: position -= line; break;
        case SB_LINEDOWN: position += line; break;
        case SB_PAGEUP: position -= (int)info.nPage; break;
        case SB_PAGEDOWN: position += (int)info.nPage; break;
        case SB_THUMBTRACK:
        case SB_THUMBPOSITION: position = info.nTrackPos; break;
        case SB_TOP: position = 0; break;
        case SB_BOTTOM: position = max_scroll(s); break;
        }
        scroll_to(s, position);
        return 0;
    }
    case WM_MOUSEWHEEL:
        scroll_to(s, s->scroll - GET_WHEEL_DELTA_WPARAM(wp) * px(hwnd, 40) / WHEEL_DELTA);
        return 0;
    case WM_CTLCOLORSTATIC:
    case WM_CTLCOLORBTN: {
        HDC dc = (HDC)wp;
        SetBkMode(dc, TRANSPARENT);
        bool quiet = false;
        for (int i = 0; i < s->rowCount; i++) {
            Row &row = s->rows[i];
            if ((HWND)lp == row.detailLabel || (row.kind == kNote && (HWND)lp == row.label) || (HWND)lp == row.value) quiet = true;
        }
        SetTextColor(dc, GetSysColor(quiet ? COLOR_GRAYTEXT : COLOR_WINDOWTEXT));
        return (LRESULT)GetSysColorBrush(COLOR_WINDOW);
    }
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static LRESULT CALLBACK settings_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    FPSettings *s = g_settings;
    if (!s || s->hwnd != hwnd) return DefWindowProcW(hwnd, msg, wp, lp);
    switch (msg) {
    case WM_FP_CHANGED:
        if (s->callbacks.changed) s->callbacks.changed(s->callbacks.context, (int32_t)wp, (int32_t)lp);
        return 0;
    case WM_FP_PAGE:
        if (s->callbacks.page) s->callbacks.page(s->callbacks.context, (int32_t)wp);
        return 0;
    case WM_FP_ACTIVATED:
        if (s->callbacks.activated) s->callbacks.activated(s->callbacks.context);
        return 0;
    case WM_NOTIFY: {
        NMHDR *n = (NMHDR *)lp;
        if (n->hwndFrom == s->tabs && n->code == TCN_SELCHANGE) {
            s->scroll = 0;
            PostMessageW(hwnd, WM_FP_PAGE, (WPARAM)TabCtrl_GetCurSel(s->tabs), 0);
        }
        return 0;
    }
    case WM_ACTIVATE:
        if (LOWORD(wp) != WA_INACTIVE) PostMessageW(hwnd, WM_FP_ACTIVATED, 0, 0);
        break;
    case WM_COMMAND:
        // Escape, through IsDialogMessage.
        if (LOWORD(wp) == IDCANCEL) { DestroyWindow(hwnd); return 0; }
        break;
    case WM_SIZE:
        layout_window(s);
        return 0;
    case WM_GETMINMAXINFO: {
        MINMAXINFO *info = (MINMAXINFO *)lp;
        info->ptMinTrackSize.x = px(hwnd, 480);
        info->ptMinTrackSize.y = px(hwnd, 360);
        return 0;
    }
    case WM_DPICHANGED: {
        make_fonts(s);
        apply_fonts(s);
        RECT *r = (RECT *)lp;
        SetWindowPos(hwnd, NULL, r->left, r->top, r->right - r->left, r->bottom - r->top, SWP_NOZORDER | SWP_NOACTIVATE);
        return 0;
    }
    case WM_ENTERSIZEMOVE:
        // Moving the window runs its own message loop. A timer keeps the deck moving meanwhile.
        fp_modal_clock_start(hwnd);
        return 0;
    case WM_EXITSIZEMOVE:
        fp_modal_clock_stop(hwnd);
        return 0;
    case WM_TIMER:
        if (wp == kModalTimer) fp_modal_tick();
        return 0;
    case WM_CLOSE:
        DestroyWindow(hwnd);
        return 0;
    case WM_DESTROY: {
        FPSettingsCallbacks callbacks = s->callbacks;
        g_settings = nullptr;
        if (s->font) DeleteObject(s->font);
        if (s->bold) DeleteObject(s->bold);
        if (s->quiet) DeleteObject(s->quiet);
        for (int i = 0; i < s->rowCount; i++) { free(s->rows[i].title); free(s->rows[i].detail); }
        free(s->rows);
        delete s;
        if (callbacks.closed) callbacks.closed(callbacks.context);
        return 0;
    }
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int32_t fp_settings_dialog_message(MSG *msg) {
    return g_settings && IsDialogMessageW(g_settings->hwnd, msg);
}

// MARK: Opening and closing

static void register_classes(void) {
    static bool done = false;
    if (done) return;
    done = true;
    INITCOMMONCONTROLSEX controls = {sizeof(controls), ICC_TAB_CLASSES | ICC_BAR_CLASSES | ICC_STANDARD_CLASSES};
    InitCommonControlsEx(&controls);
    HINSTANCE instance = GetModuleHandleW(NULL);
    WNDCLASSEXW window = {sizeof(window)};
    window.lpfnWndProc = settings_proc;
    window.hInstance = instance;
    window.hCursor = LoadCursorW(NULL, IDC_ARROW);
    window.hIcon = LoadIconW(instance, MAKEINTRESOURCEW(1));
    window.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
    window.lpszClassName = kSettingsClass;
    RegisterClassExW(&window);
    WNDCLASSEXW page = {sizeof(page)};
    page.lpfnWndProc = page_proc;
    page.hInstance = instance;
    page.hCursor = LoadCursorW(NULL, IDC_ARROW);
    page.hbrBackground = GetSysColorBrush(COLOR_WINDOW);
    page.lpszClassName = kPageClass;
    RegisterClassExW(&page);
}

FPSettings *fp_settings_open(FPSettingsCallbacks callbacks, const char *title, const char *pages, int32_t page) {
    if (g_settings) {
        fp_settings_focus(g_settings, page);
        return g_settings;
    }
    register_classes();
    FPSettings *s = new FPSettings();
    s->callbacks = callbacks;
    g_settings = s;
    HINSTANCE instance = GetModuleHandleW(NULL);

    // Centred on the monitor with the mouse pointer, which is where the tray menu was.
    POINT cursor;
    GetCursorPos(&cursor);
    HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO info = {sizeof(info)};
    GetMonitorInfoW(monitor, &info);
    UINT dx = 96, dy = 96;
    GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &dx, &dy);
    double scale = dx / 96.0;
    int width = (int)(620 * scale), height = (int)(680 * scale);
    RECT work = info.rcWork;
    if (height > work.bottom - work.top) height = work.bottom - work.top;
    int x = work.left + (work.right - work.left - width) / 2, y = work.top + (work.bottom - work.top - height) / 2;

    wchar_t *name = fp_widen(title);
    s->hwnd = CreateWindowExW(WS_EX_CONTROLPARENT, kSettingsClass, name,
                              (WS_OVERLAPPEDWINDOW & ~WS_MAXIMIZEBOX) | WS_CLIPCHILDREN, x, y, width, height,
                              NULL, NULL, instance, NULL);
    free(name);
    if (!s->hwnd) {
        g_settings = nullptr;
        delete s;
        return nullptr;
    }
    make_fonts(s);
    s->tabs = CreateWindowExW(0, WC_TABCONTROLW, L"", WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | WS_TABSTOP, 0, 0, 0, 0,
                              s->hwnd, NULL, instance, NULL);
    wchar_t *all = fp_widen(pages), *tabs[kMaxLines];
    int count = split_lines(all, tabs, kMaxLines);
    for (int i = 0; i < count; i++) {
        TCITEMW item = {};
        item.mask = TCIF_TEXT;
        item.pszText = tabs[i];
        TabCtrl_InsertItem(s->tabs, i, &item);
    }
    free(all);
    s->page = CreateWindowExW(WS_EX_CONTROLPARENT, kPageClass, L"", WS_CHILD | WS_VISIBLE | WS_VSCROLL | WS_CLIPCHILDREN,
                              0, 0, 0, 0, s->hwnd, NULL, instance, NULL);
    TabCtrl_SetCurSel(s->tabs, page);
    apply_fonts(s);
    layout_window(s);
    ShowWindow(s->hwnd, SW_SHOWNORMAL);
    SetForegroundWindow(s->hwnd);
    return s;
}

void fp_settings_focus(FPSettings *s, int32_t page) {
    if (IsIconic(s->hwnd)) ShowWindow(s->hwnd, SW_RESTORE);
    SetForegroundWindow(s->hwnd);
    if (page >= 0 && page != TabCtrl_GetCurSel(s->tabs)) {
        TabCtrl_SetCurSel(s->tabs, page);
        s->scroll = 0;
        PostMessageW(s->hwnd, WM_FP_PAGE, (WPARAM)page, 0);
    }
}

void fp_settings_close(FPSettings *s) { DestroyWindow(s->hwnd); }

// MARK: Building a page

void fp_settings_begin(FPSettings *s) {
    s->focusRow = s->focusPart = -1;
    HWND focus = GetFocus();
    for (int i = 0; i < s->rowCount; i++) {
        Row &row = s->rows[i];
        if (focus && focus == row.main) { s->focusRow = i; s->focusPart = 0; }
        for (int b = 0; b < row.buttonCount; b++)
            if (focus && focus == row.buttons[b]) { s->focusRow = i; s->focusPart = b; }
    }
    // Hidden while it's rebuilt, so the old rows don't flash.
    SendMessageW(s->page, WM_SETREDRAW, FALSE, 0);
    for (int i = 0; i < s->rowCount; i++) {
        Row &row = s->rows[i];
        HWND windows[] = {row.label, row.detailLabel, row.main, row.value};
        for (HWND w : windows) if (w) DestroyWindow(w);
        for (int b = 0; b < row.buttonCount; b++) DestroyWindow(row.buttons[b]);
        free(row.title);
        free(row.detail);
    }
    s->rowCount = 0;
}

static HWND make(FPSettings *s, const wchar_t *cls, const wchar_t *text, DWORD style, HFONT font) {
    HWND w = CreateWindowExW(0, cls, text, WS_CHILD | WS_VISIBLE | style, 0, 0, 0, 0, s->page, NULL,
                             GetModuleHandleW(NULL), NULL);
    SendMessageW(w, WM_SETFONT, (WPARAM)font, FALSE);
    return w;
}

static HWND label(FPSettings *s, const wchar_t *text, HFONT font) {
    return empty(text) ? nullptr : make(s, L"STATIC", text, SS_LEFT | SS_NOPREFIX, font);
}

/// A button or checkbox showing `text`. Win32 reads `&` in their titles as a keyboard shortcut, so each is
/// doubled to show as itself.
static HWND literal_button(FPSettings *s, const wchar_t *text, DWORD style) {
    size_t n = wcslen(text);
    wchar_t *doubled = (wchar_t *)malloc(sizeof(wchar_t) * (n * 2 + 1));
    size_t j = 0;
    for (size_t i = 0; i < n; i++) {
        doubled[j++] = text[i];
        if (text[i] == L'&') doubled[j++] = L'&';
    }
    doubled[j] = 0;
    HWND w = make(s, L"BUTTON", doubled, style | WS_TABSTOP, s->font);
    free(doubled);
    return w;
}

void fp_settings_heading(FPSettings *s, const char *text) {
    Row *row = add_row(s, kHeading);
    if (!row) return;
    row->title = fp_widen(text);
    row->label = label(s, row->title, s->bold);
}

void fp_settings_note(FPSettings *s, const char *text) {
    Row *row = add_row(s, kNote);
    if (!row) return;
    row->title = fp_widen(text);
    row->label = label(s, row->title, s->quiet);
}

/// A row's label and the sentence under it. The label goes first, so screen readers name the control after it.
static Row *titled(FPSettings *s, RowKind kind, int32_t control, const char *title, const char *detail) {
    Row *row = add_row(s, kind);
    if (!row) return nullptr;
    row->control = control;
    row->title = fp_widen(title);
    row->detail = fp_widen(detail);
    row->label = label(s, row->title, s->font);
    row->detailLabel = label(s, row->detail, s->quiet);
    return row;
}

void fp_settings_checkbox(FPSettings *s, int32_t control, const char *title, const char *detail, int32_t checked) {
    Row *row = add_row(s, kCheckbox);
    if (!row) return;
    row->control = control;
    row->title = fp_widen(title);
    row->detail = fp_widen(detail);
    row->main = literal_button(s, row->title, BS_AUTOCHECKBOX | BS_MULTILINE | BS_TOP);
    row->detailLabel = label(s, row->detail, s->quiet);
    Button_SetCheck(row->main, checked ? BST_CHECKED : BST_UNCHECKED);
    row->lastValue = checked ? 1 : 0;
}

void fp_settings_choice(FPSettings *s, int32_t control, const char *title, const char *detail, const char *options,
                        int32_t selected) {
    Row *row = titled(s, kChoice, control, title, detail);
    if (!row) return;
    row->main = make(s, WC_COMBOBOXW, L"", CBS_DROPDOWNLIST | WS_VSCROLL | WS_TABSTOP, s->font);
    wchar_t *all = fp_widen(options), *items[kMaxLines];
    int count = split_lines(all, items, kMaxLines);
    for (int i = 0; i < count; i++) SendMessageW(row->main, CB_ADDSTRING, 0, (LPARAM)items[i]);
    free(all);
    SendMessageW(row->main, CB_SETCURSEL, (WPARAM)selected, 0);
    row->lastValue = selected;
}

void fp_settings_slider(FPSettings *s, int32_t control, const char *title, const char *detail, int32_t steps,
                        int32_t step, const char *valueText) {
    Row *row = titled(s, kSlider, control, title, detail);
    if (!row) return;
    row->main = make(s, TRACKBAR_CLASSW, L"", TBS_HORZ | TBS_NOTICKS | TBS_BOTH | WS_TABSTOP, s->font);
    SendMessageW(row->main, TBM_SETRANGE, FALSE, MAKELPARAM(0, steps));
    SendMessageW(row->main, TBM_SETPAGESIZE, 0, (LPARAM)(steps / 10 > 0 ? steps / 10 : 1));
    SendMessageW(row->main, TBM_SETPOS, TRUE, (LPARAM)step);
    wchar_t *text = fp_widen(valueText);
    row->value = make(s, L"STATIC", text, SS_RIGHT | SS_NOPREFIX, s->font);
    free(text);
    row->lastValue = step;
}

void fp_settings_buttons(FPSettings *s, int32_t control, const char *title, const char *detail, const char *buttons) {
    Row *row = titled(s, kButtons, control, title, detail);
    if (!row) return;
    wchar_t *all = fp_widen(buttons), *titles[kMaxButtons];
    row->buttonCount = split_lines(all, titles, kMaxButtons);
    for (int b = 0; b < row->buttonCount; b++) row->buttons[b] = literal_button(s, titles[b], BS_PUSHBUTTON);
    free(all);
}

void fp_settings_end(FPSettings *s) {
    layout(s);
    if (s->scroll > max_scroll(s)) scroll_to(s, max_scroll(s));
    SendMessageW(s->page, WM_SETREDRAW, TRUE, 0);
    RedrawWindow(s->page, NULL, NULL, RDW_ERASE | RDW_FRAME | RDW_INVALIDATE | RDW_ALLCHILDREN);
    // The focus goes back to the control that had it, when that row is still there.
    if (s->focusRow >= 0 && s->focusRow < s->rowCount) {
        Row &row = s->rows[s->focusRow];
        HWND target = row.kind == kButtons ? (s->focusPart < row.buttonCount ? row.buttons[s->focusPart] : nullptr)
                                           : row.main;
        if (target) SetFocus(target);
    }
}

void fp_settings_set(FPSettings *s, int32_t control, int32_t value, const char *text) {
    for (int i = 0; i < s->rowCount; i++) {
        Row &row = s->rows[i];
        if (row.control != control) continue;
        row.lastValue = value;
        switch (row.kind) {
        case kCheckbox:
            Button_SetCheck(row.main, value ? BST_CHECKED : BST_UNCHECKED);
            break;
        case kChoice:
            if (SendMessageW(row.main, CB_GETCURSEL, 0, 0) != value) SendMessageW(row.main, CB_SETCURSEL, (WPARAM)value, 0);
            break;
        case kSlider:
            // Not while the user drags it: the thumb would fight the pointer.
            if (GetCapture() != row.main) SendMessageW(row.main, TBM_SETPOS, TRUE, (LPARAM)value);
            if (text) {
                wchar_t *w = fp_widen(text);
                SetWindowTextW(row.value, w);
                free(w);
            }
            break;
        default:
            break;
        }
    }
}
