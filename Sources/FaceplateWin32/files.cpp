// The open and save dialogs, for importing and exporting shared theme files.
#include "internal.h"
#include <commdlg.h>

static const wchar_t kFilter[] = L"Faceplate files (*.json)\0*.json\0All files (*.*)\0*.*\0";

static int32_t run_dialog(bool save, const char *title, const char *suggestedName, char *path, int32_t pathLength) {
    wchar_t file[MAX_PATH] = L"";
    if (suggestedName) {
        wchar_t *w = fp_widen(suggestedName);
        wcsncpy_s(file, MAX_PATH, w, _TRUNCATE);
        free(w);
    }
    wchar_t *t = fp_widen(title);
    OPENFILENAMEW ofn = {sizeof(ofn)};
    ofn.hwndOwner = GetForegroundWindow();
    ofn.lpstrFilter = kFilter;
    ofn.lpstrFile = file;
    ofn.nMaxFile = MAX_PATH;
    ofn.lpstrTitle = t;
    ofn.lpstrDefExt = L"json";
    ofn.Flags = OFN_EXPLORER | OFN_NOCHANGEDIR | (save ? OFN_OVERWRITEPROMPT : OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST);
    BOOL ok = save ? GetSaveFileNameW(&ofn) : GetOpenFileNameW(&ofn);
    free(t);
    if (!ok) return 0;
    fp_narrow(file, path, pathLength);
    return 1;
}

int32_t fp_open_file_dialog(const char *title, char *path, int32_t pathLength) {
    return run_dialog(false, title, NULL, path, pathLength);
}

int32_t fp_save_file_dialog(const char *title, const char *suggestedName, char *path, int32_t pathLength) {
    return run_dialog(true, title, suggestedName, path, pathLength);
}
