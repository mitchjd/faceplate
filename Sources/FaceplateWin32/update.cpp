// What updating needs from Windows: HTTPS downloads, a yes-or-no question, the exe's own path, and waiting for the
// old Faceplate to quit. FaceplateCore and FaceplateWindows decide everything else.
#include "internal.h"
#include <winhttp.h>

static int32_t http_fail(char *error, int32_t length, const char *what) {
    if (error && length > 0) _snprintf_s(error, (size_t)length, _TRUNCATE, "%s (error %lu).", what, GetLastError());
    return 0;
}

int32_t fp_http_get(const char *url, const char *path, char *error, int32_t errorLength) {
    wchar_t *wurl = fp_widen(url);
    wchar_t host[256] = L"", urlPath[4096] = L"";
    URL_COMPONENTS parts = {sizeof(parts)};
    parts.lpszHostName = host;
    parts.dwHostNameLength = ARRAYSIZE(host);
    // The path and the query together: an empty extra-info buffer leaves the query on the path.
    parts.lpszUrlPath = urlPath;
    parts.dwUrlPathLength = ARRAYSIZE(urlPath);
    BOOL cracked = WinHttpCrackUrl(wurl, 0, 0, &parts);
    free(wurl);
    if (!cracked) return http_fail(error, errorLength, "The address couldn't be read");

    int32_t ok = 0;
    HANDLE file = INVALID_HANDLE_VALUE;
    HINTERNET request = NULL, connection = NULL;
    HINTERNET session = WinHttpOpen(L"Faceplate", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME,
                                    WINHTTP_NO_PROXY_BYPASS, 0);
    if (!session) { http_fail(error, errorLength, "Windows' web client didn't start"); goto done; }
    // Resolve, connect, send, receive: generous, since a release is tens of megabytes on a slow line.
    WinHttpSetTimeouts(session, 30000, 30000, 30000, 120000);
    connection = WinHttpConnect(session, host, parts.nPort, 0);
    if (!connection) { http_fail(error, errorLength, "Couldn't reach GitHub"); goto done; }
    request = WinHttpOpenRequest(connection, L"GET", urlPath, NULL, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES,
                                 parts.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!request) { http_fail(error, errorLength, "Couldn't reach GitHub"); goto done; }
    // Release files redirect to GitHub's download host. WinHTTP follows HTTPS-to-HTTPS redirects by itself.
    if (!WinHttpSendRequest(request, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) ||
        !WinHttpReceiveResponse(request, NULL)) {
        http_fail(error, errorLength, "Couldn't reach GitHub. Check the internet connection");
        goto done;
    }
    {
        DWORD status = 0, size = sizeof(status);
        WinHttpQueryHeaders(request, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                            &status, &size, WINHTTP_NO_HEADER_INDEX);
        if (status != 200) {
            if (error && errorLength > 0)
                _snprintf_s(error, (size_t)errorLength, _TRUNCATE, "GitHub answered with status %lu.", status);
            goto done;
        }
    }
    {
        wchar_t *wpath = fp_widen(path);
        file = CreateFileW(wpath, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, NULL);
        free(wpath);
    }
    if (file == INVALID_HANDLE_VALUE) { http_fail(error, errorLength, "Couldn't save the download"); goto done; }
    for (;;) {
        static char buffer[64 * 1024];
        DWORD read = 0, written = 0;
        if (!WinHttpReadData(request, buffer, sizeof(buffer), &read)) {
            http_fail(error, errorLength, "The download stopped");
            goto done;
        }
        if (read == 0) break;
        if (!WriteFile(file, buffer, read, &written, NULL) || written != read) {
            http_fail(error, errorLength, "Couldn't save the download");
            goto done;
        }
    }
    ok = 1;

done:
    if (file != INVALID_HANDLE_VALUE) CloseHandle(file);
    if (request) WinHttpCloseHandle(request);
    if (connection) WinHttpCloseHandle(connection);
    if (session) WinHttpCloseHandle(session);
    return ok;
}

int32_t fp_confirm(const char *title, const char *text) {
    wchar_t *t = fp_widen(title), *m = fp_widen(text);
    int answer = MessageBoxW(NULL, m, t, MB_OKCANCEL | MB_ICONQUESTION | MB_SETFOREGROUND);
    free(t);
    free(m);
    return answer == IDOK ? 1 : 0;
}

void fp_exe_path(char *path, int32_t pathLength) {
    wchar_t w[MAX_PATH * 2] = L"";
    GetModuleFileNameW(NULL, w, ARRAYSIZE(w));
    fp_narrow(w, path, pathLength);
}

void fp_wait_for_process(uint32_t pid, int32_t milliseconds) {
    HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, pid);
    if (!process) return;
    WaitForSingleObject(process, (DWORD)milliseconds);
    CloseHandle(process);
}
