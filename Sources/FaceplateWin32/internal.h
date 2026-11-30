// Shared by the FaceplateWin32 sources. Not part of the interface Swift sees.
#pragma once
#ifndef UNICODE
#define UNICODE
#define _UNICODE
#endif
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "faceplatewin32.h"

/// A UTF-8 string as a newly allocated UTF-16 one. Free it with free().
static inline wchar_t *fp_widen(const char *s) {
    int n = MultiByteToWideChar(CP_UTF8, 0, s ? s : "", -1, NULL, 0);
    wchar_t *w = (wchar_t *)malloc(sizeof(wchar_t) * (n > 0 ? n : 1));
    if (n > 0) MultiByteToWideChar(CP_UTF8, 0, s ? s : "", -1, w, n); else w[0] = 0;
    return w;
}

/// UTF-16 into a UTF-8 buffer, always terminated.
static inline void fp_narrow(const wchar_t *w, char *out, int outLength) {
    if (outLength <= 0) return;
    int n = WideCharToMultiByte(CP_UTF8, 0, w, -1, out, outLength, NULL, NULL);
    if (n <= 0) out[0] = 0;
    out[outLength - 1] = 0;
}

static inline void fp_error(char *error, int32_t length, const char *what, HRESULT hr) {
    if (error && length > 0) _snprintf_s(error, (size_t)length, _TRUNCATE, "%s (0x%08lX)", what, (unsigned long)hr);
}

template <class T> static inline void fp_release(T *&p) {
    if (p) { p->Release(); p = nullptr; }
}

/// The timer that keeps the deck moving while a window is moved or resized, or a menu is open: those run their
/// own message loops, which never return to fp_run.
enum { kModalTimer = 1 };
void fp_modal_clock_start(HWND hwnd);
void fp_modal_clock_stop(HWND hwnd);
/// One frame, for a window that receives kModalTimer.
void fp_modal_tick(void);
/// Keyboard navigation in the settings window. Returns nonzero when the message was handled.
int32_t fp_settings_dialog_message(MSG *msg);

struct FPRenderer;
FPRenderer *fp_renderer_create(HWND hwnd, char *error, int32_t errorLength);
void fp_renderer_destroy(FPRenderer *r);
int32_t fp_renderer_begin(FPRenderer *r);
void fp_renderer_cells(FPRenderer *r, FPViewport viewport, const FPCell *cells, int32_t count, FPCellStyle style);
void fp_renderer_labels(FPRenderer *r, FPViewport viewport, const char *texts, const double *positions, int32_t count,
                        const float color[4], int32_t orientation);
void fp_renderer_end(FPRenderer *r, FPPost post);
