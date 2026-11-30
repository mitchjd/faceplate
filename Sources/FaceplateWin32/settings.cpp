// The settings window: a tab per page, and under it a scrolling page of rows. Swift describes the rows from
// FaceplateCore's SettingsLayout; this file only creates the Win32 controls, lays them out and reports changes.
#include "internal.h"
#include <commctrl.h>
#include <windowsx.h>
#include <shellscalingapi.h>
#include <vector>
#include <string>

static const wchar_t *kSettingsClass = L"Faceplate.Settings";
static const wchar_t *kPageClass = L"Faceplate.SettingsPage";

enum {
    /// A control changed. Posted, so Swift never rebuilds a page inside the control's own notification.
    WM_FP_CHANGED = WM_APP + 10,
    WM_FP_PAGE = WM_APP + 11,
    WM_FP_ACTIVATED = WM_APP + 12,
};

enum RowKind { kHeading, kNote, kCheckbox, kChoice, kSlider, kButtons };

struct Row {
    RowKind kind;
    int32_t control = 0;
    std::wstring title, detail;
    HWND label = nullptr, detailLabel = nullptr, main = nullptr, value = nullptr;
    std::vector<HWND> buttons;
    int32_t lastValue = -1;
};

struct FPSettings {
    HWND hwnd = nullptr, tabs = nullptr, page = nullptr;
    FPSettingsCallbacks callbacks = {};
    std::vector<Row> rows;
    HFONT font = nullptr, bold = nullptr, small = nullptr;
    int scroll = 0, contentHeight = 0;
    /// Which row and which of its windows had the focus before a rebuild, so it can go back there.
    int focusRow = -1, focusPart = -1;
};

static FPSettings *g_settings = nullptr;

static std::wstring widen(const char *s) {
    wchar_t *w = fp_widen(s);
    std::wstring out(w);
    free(w);
    return out;
}

/// Lines of a newline-separated UTF-8 list.
static std::vector<std::wstring> lines(const char *s) {
    std::vector<std::wstring> out;
    std::wstring all = widen(s), line;
    for (wchar_t c : all) {
        if (c == L'\n') { out.push_back(line); line.clear(); } else line.push_back(c);
    }
    if (!line.empty() || (!all.empty() && all.back() != L'\n')) out.push_back(line);
    return out;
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
    if (s->small) DeleteObject(s->small);
    s->font = CreateFontIndirectW(&base);
    LOGFONTW bold = base;
    bold.lfWeight = FW_SEMIBOLD;
    bold.lfHeight = base.lfHeight * 11 / 10;
    s->bold = CreateFontIndirectW(&bold);
    LOGFONTW small = base;
    small.lfHeight = base.lfHeight * 9 / 10;
    s->small = CreateFontIndirectW(&small);
}

/// The height `text` takes in `font`, wrapped to `width` pixels.
static int text_height(HWND hwnd, HFONT font, const std::wstring &text, int width) {
    if (text.empty()) return 0;
    HDC dc = GetDC(hwnd);
    HGDIOBJ old = SelectObject(dc, font);
    RECT r = {0, 0, width, 0};
    DrawTextW(dc, text.c_str(), (int)text.size(), &r, DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX);
    SelectObject(dc, old);
    ReleaseDC(hwnd, dc);
    return r.bottom - r.top;
}

static int text_width(HWND hwnd, HFONT font, const std::wstring &text) {
    HDC dc = GetDC(hwnd);
    HGDIOBJ old = SelectObject(dc, font);
    SIZE size = {};
    GetTextExtentPoint32W(dc, text.c_str(), (int)text.size(), &size);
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
    for (Row &row : s->rows) {
        switch (row.kind) {
        case kHeading: {
            if (!first) y += px(p, 16);
            int h = text_height(p, s->bold, row.title, right - m);
            place(row.label, m, y, right - m, h);
            y += h + px(p, 8);
            break;
        }
        case kNote: {
            int h = text_height(p, s->small, row.title, right - m);
            place(row.label, m, y, right - m, h);
            y += h + px(p, 12);
            break;
        }
        case kCheckbox: {
            int h = text_height(p, s->font, row.title, right - m - px(p, 24)) + px(p, 6);
            place(row.main, m, y, right - m, h);
            y += h;
            if (row.detailLabel) {
                int indent = px(p, 20), dh = text_height(p, s->small, row.detail, right - m - indent);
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
            int dh = text_height(p, s->small, row.detail, labelWidth);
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
                int total = 0;
                std::vector<int> widths;
                for (HWND b : row.buttons) {
                    wchar_t text[256];
                    GetWindowTextW(b, text, 256);
                    int w = text_width(p, s->font, text) + px(p, 28);
                    if (w < px(p, 88)) w = px(p, 88);
                    widths.push_back(w);
                    total += w + (total ? px(p, 8) : 0);
                }
                int x = right - total;
                for (size_t i = 0; i < row.buttons.size(); i++) {
                    place(row.buttons[i], x, y, widths[i], controlHeight);
                    x += widths[i] + px(p, 8);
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
    for (Row &row : s->rows) {
        HFONT labelFont = row.kind == kHeading ? s->bold : row.kind == kNote ? s->small : s->font;
        if (row.label) SendMessageW(row.label, WM_SETFONT, (WPARAM)labelFont, TRUE);
        if (row.detailLabel) SendMessageW(row.detailLabel, WM_SETFONT, (WPARAM)s->small, TRUE);
        if (row.main) SendMessageW(row.main, WM_SETFONT, (WPARAM)s->font, TRUE);
        if (row.value) SendMessageW(row.value, WM_SETFONT, (WPARAM)s->font, TRUE);
        for (HWND b : row.buttons) SendMessageW(b, WM_SETFONT, (WPARAM)s->font, TRUE);
    }
}

// MARK: Window procedures

static Row *row_for(FPSettings *s, HWND control, int *part) {
    for (Row &row : s->rows) {
        if (row.main == control) { *part = 0; return &row; }
        for (size_t i = 0; i < row.buttons.size(); i++)
            if (row.buttons[i] == control) { *part = (int)i; return &row; }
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
        for (Row &row : s->rows)
            if ((HWND)lp == row.detailLabel || (row.kind == kNote && (HWND)lp == row.label) || (HWND)lp == row.value) quiet = true;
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
        if (s->small) DeleteObject(s->small);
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

    std::wstring name = widen(title);
    s->hwnd = CreateWindowExW(WS_EX_CONTROLPARENT, kSettingsClass, name.c_str(),
                              (WS_OVERLAPPEDWINDOW & ~WS_MAXIMIZEBOX) | WS_CLIPCHILDREN, x, y, width, height,
                              NULL, NULL, instance, NULL);
    if (!s->hwnd) {
        g_settings = nullptr;
        delete s;
        return nullptr;
    }
    make_fonts(s);
    s->tabs = CreateWindowExW(0, WC_TABCONTROLW, L"", WS_CHILD | WS_VISIBLE | WS_CLIPSIBLINGS | WS_TABSTOP, 0, 0, 0, 0,
                              s->hwnd, NULL, instance, NULL);
    int index = 0;
    for (std::wstring &tab : lines(pages)) {
        TCITEMW item = {};
        item.mask = TCIF_TEXT;
        item.pszText = (wchar_t *)tab.c_str();
        TabCtrl_InsertItem(s->tabs, index++, &item);
    }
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
    for (size_t i = 0; i < s->rows.size(); i++) {
        Row &row = s->rows[i];
        if (focus && focus == row.main) { s->focusRow = (int)i; s->focusPart = 0; }
        for (size_t b = 0; b < row.buttons.size(); b++)
            if (focus && focus == row.buttons[b]) { s->focusRow = (int)i; s->focusPart = (int)b; }
    }
    // Hidden while it's rebuilt, so the old rows don't flash.
    SendMessageW(s->page, WM_SETREDRAW, FALSE, 0);
    for (Row &row : s->rows) {
        for (HWND w : {row.label, row.detailLabel, row.main, row.value}) if (w) DestroyWindow(w);
        for (HWND b : row.buttons) DestroyWindow(b);
    }
    s->rows.clear();
}

static HWND make(FPSettings *s, const wchar_t *cls, const std::wstring &text, DWORD style, HFONT font) {
    HWND w = CreateWindowExW(0, cls, text.c_str(), WS_CHILD | WS_VISIBLE | style, 0, 0, 0, 0, s->page, NULL,
                             GetModuleHandleW(NULL), NULL);
    SendMessageW(w, WM_SETFONT, (WPARAM)font, FALSE);
    return w;
}

static HWND label(FPSettings *s, const std::wstring &text, HFONT font) {
    return text.empty() ? nullptr : make(s, L"STATIC", text, SS_LEFT | SS_NOPREFIX, font);
}

/// Win32 buttons and checkboxes read `&` as a keyboard shortcut. Doubled, it shows as itself.
static std::wstring literal(const std::wstring &text) {
    std::wstring out;
    for (wchar_t c : text) { out.push_back(c); if (c == L'&') out.push_back(L'&'); }
    return out;
}

void fp_settings_heading(FPSettings *s, const char *text) {
    Row row{kHeading};
    row.title = widen(text);
    row.label = label(s, row.title, s->bold);
    s->rows.push_back(row);
}

void fp_settings_note(FPSettings *s, const char *text) {
    Row row{kNote};
    row.title = widen(text);
    row.label = label(s, row.title, s->small);
    s->rows.push_back(row);
}

/// A row's label and the sentence under it. The label goes first, so screen readers name the control after it.
static Row titled(FPSettings *s, RowKind kind, int32_t control, const char *title, const char *detail) {
    Row row{kind};
    row.control = control;
    row.title = widen(title);
    row.detail = widen(detail);
    row.label = label(s, row.title, s->font);
    row.detailLabel = label(s, row.detail, s->small);
    return row;
}

void fp_settings_checkbox(FPSettings *s, int32_t control, const char *title, const char *detail, int32_t checked) {
    Row row{kCheckbox};
    row.control = control;
    row.title = widen(title);
    row.detail = widen(detail);
    row.main = make(s, L"BUTTON", literal(row.title), BS_AUTOCHECKBOX | BS_MULTILINE | BS_TOP | WS_TABSTOP, s->font);
    row.detailLabel = label(s, row.detail, s->small);
    Button_SetCheck(row.main, checked ? BST_CHECKED : BST_UNCHECKED);
    row.lastValue = checked ? 1 : 0;
    s->rows.push_back(row);
}

void fp_settings_choice(FPSettings *s, int32_t control, const char *title, const char *detail, const char *options,
                        int32_t selected) {
    Row row = titled(s, kChoice, control, title, detail);
    row.main = make(s, WC_COMBOBOXW, L"", CBS_DROPDOWNLIST | WS_VSCROLL | WS_TABSTOP, s->font);
    for (std::wstring &option : lines(options)) SendMessageW(row.main, CB_ADDSTRING, 0, (LPARAM)option.c_str());
    SendMessageW(row.main, CB_SETCURSEL, (WPARAM)selected, 0);
    row.lastValue = selected;
    s->rows.push_back(row);
}

void fp_settings_slider(FPSettings *s, int32_t control, const char *title, const char *detail, int32_t steps,
                        int32_t step, const char *valueText) {
    Row row = titled(s, kSlider, control, title, detail);
    row.main = make(s, TRACKBAR_CLASSW, L"", TBS_HORZ | TBS_NOTICKS | TBS_BOTH | WS_TABSTOP, s->font);
    SendMessageW(row.main, TBM_SETRANGE, FALSE, MAKELPARAM(0, steps));
    SendMessageW(row.main, TBM_SETPAGESIZE, 0, (LPARAM)(steps / 10 > 0 ? steps / 10 : 1));
    SendMessageW(row.main, TBM_SETPOS, TRUE, (LPARAM)step);
    row.value = make(s, L"STATIC", widen(valueText), SS_RIGHT | SS_NOPREFIX, s->font);
    row.lastValue = step;
    s->rows.push_back(row);
}

void fp_settings_buttons(FPSettings *s, int32_t control, const char *title, const char *detail, const char *buttons) {
    Row row = titled(s, kButtons, control, title, detail);
    for (std::wstring &text : lines(buttons))
        row.buttons.push_back(make(s, L"BUTTON", literal(text), BS_PUSHBUTTON | WS_TABSTOP, s->font));
    s->rows.push_back(row);
}

void fp_settings_end(FPSettings *s) {
    layout(s);
    if (s->scroll > max_scroll(s)) scroll_to(s, max_scroll(s));
    SendMessageW(s->page, WM_SETREDRAW, TRUE, 0);
    RedrawWindow(s->page, NULL, NULL, RDW_ERASE | RDW_FRAME | RDW_INVALIDATE | RDW_ALLCHILDREN);
    // The focus goes back to the control that had it, when that row is still there.
    if (s->focusRow >= 0 && s->focusRow < (int)s->rows.size()) {
        Row &row = s->rows[s->focusRow];
        HWND target = row.kind == kButtons ? (s->focusPart < (int)row.buttons.size() ? row.buttons[s->focusPart] : nullptr)
                                           : row.main;
        if (target) SetFocus(target);
    }
}

void fp_settings_set(FPSettings *s, int32_t control, int32_t value, const char *text) {
    for (Row &row : s->rows) {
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
            if (text) SetWindowTextW(row.value, widen(text).c_str());
            break;
        default:
            break;
        }
    }
}
