// What the system media controls (the volume flyout's player) say is playing. Spotify, browsers and most other
// players publish there. The WinRT calls are asynchronous and may block, so a worker thread asks every two
// seconds and fp_now_playing only reads its last answer.
#include "internal.h"
#include <roapi.h>
#include <winstring.h>
#include <windows.media.control.h>

using namespace ABI::Windows::Media::Control;
using ABI::Windows::Foundation::IAsyncInfo;
using ABI::Windows::Foundation::IAsyncOperation;

static SRWLOCK lock = SRWLOCK_INIT;
static char lastTitle[512];
static char lastApp[260];
static int32_t lastPlaying = 0;
static INIT_ONCE started = INIT_ONCE_STATIC_INIT;

/// Waits for an async operation to finish, then takes its result. Gives up after three seconds.
template <class Result, class Out> static HRESULT await(IAsyncOperation<Result> *operation, Out **out) {
    IAsyncInfo *info = nullptr;
    HRESULT hr = operation->QueryInterface(__uuidof(IAsyncInfo), (void **)&info);
    if (FAILED(hr)) return hr;
    ABI::Windows::Foundation::AsyncStatus status = ABI::Windows::Foundation::AsyncStatus::Started;
    for (int i = 0; i < 300; i++) {
        hr = info->get_Status(&status);
        if (FAILED(hr) || status != ABI::Windows::Foundation::AsyncStatus::Started) break;
        Sleep(10);
    }
    fp_release(info);
    if (FAILED(hr)) return hr;
    if (status != ABI::Windows::Foundation::AsyncStatus::Completed) return E_FAIL;
    return operation->GetResults(out);
}

static void narrow(HSTRING s, char *out, int length) {
    UINT32 n = 0;
    const wchar_t *raw = s ? WindowsGetStringRawBuffer(s, &n) : L"";
    fp_narrow(raw ? raw : L"", out, length);
}

/// One look at the current session. Leaves `title` empty when nothing plays.
static void check(IGlobalSystemMediaTransportControlsSessionManager *manager, char *title, int titleLength,
                  char *app, int appLength, int32_t *playing) {
    title[0] = app[0] = 0;
    *playing = 0;
    IGlobalSystemMediaTransportControlsSession *session = nullptr;
    if (FAILED(manager->GetCurrentSession(&session)) || !session) return;

    IGlobalSystemMediaTransportControlsSessionPlaybackInfo *playback = nullptr;
    GlobalSystemMediaTransportControlsSessionPlaybackStatus status =
        GlobalSystemMediaTransportControlsSessionPlaybackStatus_Closed;
    if (SUCCEEDED(session->GetPlaybackInfo(&playback)) && playback) playback->get_PlaybackStatus(&status);
    fp_release(playback);

    if (status == GlobalSystemMediaTransportControlsSessionPlaybackStatus_Playing) {
        IAsyncOperation<GlobalSystemMediaTransportControlsSessionMediaProperties *> *operation = nullptr;
        IGlobalSystemMediaTransportControlsSessionMediaProperties *properties = nullptr;
        if (SUCCEEDED(session->TryGetMediaPropertiesAsync(&operation)) && operation &&
            SUCCEEDED(await(operation, &properties)) && properties) {
            HSTRING s = nullptr;
            if (SUCCEEDED(properties->get_Title(&s))) narrow(s, title, titleLength);
            WindowsDeleteString(s);
            s = nullptr;
            if (SUCCEEDED(session->get_SourceAppUserModelId(&s))) narrow(s, app, appLength);
            WindowsDeleteString(s);
            *playing = title[0] != 0;
        }
        fp_release(properties);
        fp_release(operation);
    }
    fp_release(session);
}

static DWORD WINAPI watch(void *) {
    if (FAILED(RoInitialize(RO_INIT_MULTITHREADED))) return 0;
    IGlobalSystemMediaTransportControlsSessionManagerStatics *statics = nullptr;
    IGlobalSystemMediaTransportControlsSessionManager *manager = nullptr;
    HSTRING_HEADER header;
    HSTRING name = nullptr;
    const wchar_t *className = RuntimeClass_Windows_Media_Control_GlobalSystemMediaTransportControlsSessionManager;
    if (SUCCEEDED(WindowsCreateStringReference(className, (UINT32)wcslen(className), &header, &name)) &&
        SUCCEEDED(RoGetActivationFactory(name, __uuidof(IGlobalSystemMediaTransportControlsSessionManagerStatics),
                                         (void **)&statics))) {
        IAsyncOperation<GlobalSystemMediaTransportControlsSessionManager *> *operation = nullptr;
        if (SUCCEEDED(statics->RequestAsync(&operation)) && operation) await(operation, &manager);
        fp_release(operation);
    }
    fp_release(statics);
    // Without the media controls (older Windows, or a stripped-down install), titles simply never show.
    if (!manager) return 0;

    char title[512], app[260];
    for (;;) {
        int32_t playing = 0;
        check(manager, title, sizeof title, app, sizeof app, &playing);
        AcquireSRWLockExclusive(&lock);
        memcpy(lastTitle, title, sizeof title);
        memcpy(lastApp, app, sizeof app);
        lastPlaying = playing;
        ReleaseSRWLockExclusive(&lock);
        Sleep(2000);
    }
}

static BOOL CALLBACK start(INIT_ONCE *, void *, void **) {
    HANDLE thread = CreateThread(NULL, 0, watch, NULL, 0, NULL);
    if (thread) CloseHandle(thread);
    return TRUE;
}

int32_t fp_now_playing(char *title, int32_t titleLength, char *app, int32_t appLength) {
    InitOnceExecuteOnce(&started, start, NULL, NULL);
    AcquireSRWLockShared(&lock);
    if (title && titleLength > 0) _snprintf_s(title, (size_t)titleLength, _TRUNCATE, "%s", lastTitle);
    if (app && appLength > 0) _snprintf_s(app, (size_t)appLength, _TRUNCATE, "%s", lastApp);
    int32_t playing = lastPlaying;
    ReleaseSRWLockShared(&lock);
    return playing;
}
