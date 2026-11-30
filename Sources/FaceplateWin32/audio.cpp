// WASAPI loopback capture of the default output device or of one process tree, and the list of apps
// that have audio sessions. Samples arrive on a capture thread, mixed to mono.
#include "internal.h"
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <audiopolicy.h>
#include <audioclientactivationparams.h>
#include <tlhelp32.h>

// MARK: Activating a process loopback client

/// ActivateAudioInterfaceAsync reports back through this object. It is agile, so the call completes on a
/// worker thread while the capture thread waits on `done`.
struct Completion : IActivateAudioInterfaceCompletionHandler, IAgileObject {
    LONG refs = 1;
    HANDLE done = CreateEventW(NULL, TRUE, FALSE, NULL);

    STDMETHODIMP QueryInterface(REFIID riid, void **out) override {
        if (riid == __uuidof(IUnknown) || riid == __uuidof(IActivateAudioInterfaceCompletionHandler)) {
            *out = static_cast<IActivateAudioInterfaceCompletionHandler *>(this);
        } else if (riid == __uuidof(IAgileObject)) {
            *out = static_cast<IAgileObject *>(this);
        } else {
            *out = nullptr;
            return E_NOINTERFACE;
        }
        AddRef();
        return S_OK;
    }
    STDMETHODIMP_(ULONG) AddRef() override { return (ULONG)InterlockedIncrement(&refs); }
    STDMETHODIMP_(ULONG) Release() override {
        LONG n = InterlockedDecrement(&refs);
        if (n == 0) {
            CloseHandle(done);
            delete this;
        }
        return (ULONG)n;
    }
    STDMETHODIMP ActivateCompleted(IActivateAudioInterfaceAsyncOperation *) override {
        SetEvent(done);
        return S_OK;
    }
};

static HRESULT open_process(uint32_t pid, IAudioClient **client) {
    AUDIOCLIENT_ACTIVATION_PARAMS params = {};
    params.ActivationType = AUDIOCLIENT_ACTIVATION_TYPE_PROCESS_LOOPBACK;
    params.ProcessLoopbackParams.TargetProcessId = pid;
    params.ProcessLoopbackParams.ProcessLoopbackMode = PROCESS_LOOPBACK_MODE_INCLUDE_TARGET_PROCESS_TREE;
    PROPVARIANT activation = {};
    activation.vt = VT_BLOB;
    activation.blob.cbSize = sizeof(params);
    activation.blob.pBlobData = (BYTE *)&params;

    Completion *completion = new Completion();
    IActivateAudioInterfaceAsyncOperation *operation = nullptr;
    HRESULT hr = ActivateAudioInterfaceAsync(VIRTUAL_AUDIO_DEVICE_PROCESS_LOOPBACK, __uuidof(IAudioClient), &activation,
                                             completion, &operation);
    if (SUCCEEDED(hr)) {
        hr = WaitForSingleObject(completion->done, 5000) == WAIT_OBJECT_0 ? S_OK : HRESULT_FROM_WIN32(ERROR_TIMEOUT);
    }
    if (SUCCEEDED(hr)) {
        HRESULT result = E_FAIL;
        IUnknown *unknown = nullptr;
        hr = operation->GetActivateResult(&result, &unknown);
        if (SUCCEEDED(hr)) hr = result;
        if (SUCCEEDED(hr) && unknown) hr = unknown->QueryInterface(__uuidof(IAudioClient), (void **)client);
        fp_release(unknown);
    }
    fp_release(operation);
    completion->Release();
    return hr;
}

static HRESULT default_output(IMMDevice **device) {
    IMMDeviceEnumerator *enumerator = nullptr;
    HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), NULL, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator),
                                  (void **)&enumerator);
    if (SUCCEEDED(hr)) hr = enumerator->GetDefaultAudioEndpoint(eRender, eConsole, device);
    fp_release(enumerator);
    return hr;
}

static HRESULT open_system(IAudioClient **client) {
    IMMDevice *device = nullptr;
    HRESULT hr = default_output(&device);
    if (SUCCEEDED(hr)) hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, NULL, (void **)client);
    fp_release(device);
    return hr;
}

// MARK: Capture

enum SampleKind { kFloat32, kInt16, kInt32, kUnsupported };

struct FPCapture {
    uint32_t pid = 0;
    FPSamples callback = nullptr;
    void *context = nullptr;
    HANDLE thread = nullptr;
    HANDLE ready = CreateEventW(NULL, TRUE, FALSE, NULL);
    HANDLE stop = CreateEventW(NULL, TRUE, FALSE, NULL);
    volatile LONG alive = 0;
    HRESULT result = E_FAIL;
    double sampleRate = 48000;
    char error[256] = {};
    float *mono = nullptr;
    UINT32 monoCapacity = 0;
};

static SampleKind kind_of(const WAVEFORMATEX *format) {
    WORD tag = format->wFormatTag;
    if (tag == WAVE_FORMAT_EXTENSIBLE) tag = (WORD)((const WAVEFORMATEXTENSIBLE *)format)->SubFormat.Data1;
    if (tag == WAVE_FORMAT_IEEE_FLOAT && format->wBitsPerSample == 32) return kFloat32;
    if (tag == WAVE_FORMAT_PCM && format->wBitsPerSample == 16) return kInt16;
    if (tag == WAVE_FORMAT_PCM && format->wBitsPerSample == 32) return kInt32;
    return kUnsupported;
}

static void deliver(FPCapture *c, const BYTE *data, UINT32 frames, DWORD flags, int channels, SampleKind kind) {
    if (frames > c->monoCapacity) {
        free(c->mono);
        c->mono = (float *)malloc(sizeof(float) * frames);
        c->monoCapacity = frames;
    }
    if ((flags & AUDCLNT_BUFFERFLAGS_SILENT) || !data) {
        memset(c->mono, 0, sizeof(float) * frames);
    } else {
        float scale = 1.0f / channels;
        for (UINT32 i = 0; i < frames; i++) {
            float sum = 0;
            for (int ch = 0; ch < channels; ch++) {
                size_t index = (size_t)i * channels + ch;
                switch (kind) {
                case kFloat32: sum += ((const float *)data)[index]; break;
                case kInt16: sum += ((const int16_t *)data)[index] / 32768.0f; break;
                case kInt32: sum += ((const int32_t *)data)[index] / 2147483648.0f; break;
                default: break;
                }
            }
            c->mono[i] = sum * scale;
        }
    }
    c->callback(c->context, c->mono, (int32_t)frames);
}

static DWORD WINAPI capture_thread(void *parameter) {
    FPCapture *c = (FPCapture *)parameter;
    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    IAudioClient *client = nullptr;
    IAudioCaptureClient *capture = nullptr;
    WAVEFORMATEX *mixFormat = nullptr;
    HANDLE packets = CreateEventW(NULL, FALSE, FALSE, NULL);

    // A process capture has no mix format of its own: it converts to whatever is asked for.
    WAVEFORMATEX processFormat = {};
    processFormat.wFormatTag = WAVE_FORMAT_PCM;
    processFormat.nChannels = 2;
    processFormat.nSamplesPerSec = 48000;
    processFormat.wBitsPerSample = 16;
    processFormat.nBlockAlign = 4;
    processFormat.nAvgBytesPerSec = 48000 * 4;

    HRESULT hr = c->pid ? open_process(c->pid, &client) : open_system(&client);
    if (FAILED(hr)) fp_error(c->error, sizeof(c->error), c->pid ? "Couldn't capture that app" : "Couldn't open the output device", hr);
    const WAVEFORMATEX *format = &processFormat;
    if (SUCCEEDED(hr) && !c->pid) {
        hr = client->GetMixFormat(&mixFormat);
        format = mixFormat;
    }
    SampleKind kind = SUCCEEDED(hr) ? kind_of(format) : kUnsupported;
    if (SUCCEEDED(hr) && kind == kUnsupported) {
        hr = AUDCLNT_E_UNSUPPORTED_FORMAT;
        fp_error(c->error, sizeof(c->error), "The output device's format isn't supported", hr);
    }
    if (SUCCEEDED(hr)) {
        DWORD flags = AUDCLNT_STREAMFLAGS_LOOPBACK;
        if (c->pid) flags |= AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY;
        hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 2000000, 0, format, NULL);
        if (SUCCEEDED(hr) && c->pid) hr = client->SetEventHandle(packets);
        if (SUCCEEDED(hr)) hr = client->GetService(__uuidof(IAudioCaptureClient), (void **)&capture);
        if (SUCCEEDED(hr)) hr = client->Start();
        if (FAILED(hr) && !c->error[0]) fp_error(c->error, sizeof(c->error), "Couldn't start audio capture", hr);
    }
    int channels = format->nChannels > 0 ? format->nChannels : 1;
    c->sampleRate = format->nSamplesPerSec;
    c->result = hr;
    InterlockedExchange(&c->alive, SUCCEEDED(hr) ? 1 : 0);
    SetEvent(c->ready);

    // System loopback is polled. A process capture signals each packet. Both drain everything waiting.
    while (SUCCEEDED(hr)) {
        HANDLE waits[2] = {c->stop, packets};
        if (WaitForMultipleObjects(2, waits, FALSE, 10) == WAIT_OBJECT_0) break;
        UINT32 size = 0;
        while (SUCCEEDED(hr = capture->GetNextPacketSize(&size)) && size > 0) {
            BYTE *data = nullptr;
            UINT32 frames = 0;
            DWORD flags = 0;
            hr = capture->GetBuffer(&data, &frames, &flags, NULL, NULL);
            if (FAILED(hr)) break;
            if (frames > 0) deliver(c, data, frames, flags, channels, kind);
            capture->ReleaseBuffer(frames);
        }
    }
    // A failure here usually means the output device changed or went away. The feed starts a new capture.
    InterlockedExchange(&c->alive, 0);

    if (client) client->Stop();
    fp_release(capture);
    fp_release(client);
    if (mixFormat) CoTaskMemFree(mixFormat);
    CloseHandle(packets);
    CoUninitialize();
    return 0;
}

static void free_capture(FPCapture *c) {
    CloseHandle(c->ready);
    CloseHandle(c->stop);
    free(c->mono);
    delete c;
}

FPCapture *fp_capture_start(uint32_t pid, FPSamples callback, void *context, double *sampleRate, char *error,
                            int32_t errorLength) {
    FPCapture *c = new FPCapture();
    c->pid = pid;
    c->callback = callback;
    c->context = context;
    c->thread = CreateThread(NULL, 0, capture_thread, c, 0, NULL);
    if (!c->thread) {
        fp_error(error, errorLength, "Couldn't start the capture thread", HRESULT_FROM_WIN32(GetLastError()));
        free_capture(c);
        return nullptr;
    }
    WaitForSingleObject(c->ready, INFINITE);
    if (FAILED(c->result)) {
        WaitForSingleObject(c->thread, INFINITE);
        CloseHandle(c->thread);
        if (error && errorLength > 0) strncpy_s(error, (size_t)errorLength, c->error, _TRUNCATE);
        free_capture(c);
        return nullptr;
    }
    if (sampleRate) *sampleRate = c->sampleRate;
    return c;
}

int32_t fp_capture_alive(FPCapture *c) { return InterlockedCompareExchange(&c->alive, 0, 0) != 0; }

void fp_capture_stop(FPCapture *c) {
    if (!c) return;
    SetEvent(c->stop);
    WaitForSingleObject(c->thread, INFINITE);
    CloseHandle(c->thread);
    free_capture(c);
}

// MARK: Apps with audio

struct ProcessEntry { DWORD pid, parent; wchar_t exe[MAX_PATH]; };

/// Browsers and similar apps play audio from child processes. Capturing the topmost process with the same
/// executable takes in the whole app.
static DWORD root_process(DWORD pid, const ProcessEntry *entries, int count) {
    auto find = [&](DWORD p) -> const ProcessEntry * {
        for (int i = 0; i < count; i++)
            if (entries[i].pid == p) return &entries[i];
        return nullptr;
    };
    const ProcessEntry *current = find(pid);
    for (int depth = 0; current && depth < 32; depth++) {
        const ProcessEntry *parent = find(current->parent);
        if (!parent || parent->pid == current->pid || _wcsicmp(parent->exe, current->exe) != 0) break;
        current = parent;
    }
    return current ? current->pid : pid;
}

/// The app's name from its version information, such as "Spotify" or "Google Chrome".
static void display_name(const wchar_t *path, const wchar_t *exe, char *out, int outLength) {
    DWORD handle = 0, size = GetFileVersionInfoSizeW(path, &handle);
    if (size > 0) {
        void *info = malloc(size);
        struct Translation { WORD language, codePage; } *translations = nullptr;
        UINT length = 0;
        if (GetFileVersionInfoW(path, 0, size, info) &&
            VerQueryValueW(info, L"\\VarFileInfo\\Translation", (void **)&translations, &length) && length >= sizeof(Translation)) {
            wchar_t key[64];
            _snwprintf_s(key, 64, _TRUNCATE, L"\\StringFileInfo\\%04x%04x\\FileDescription", translations[0].language,
                         translations[0].codePage);
            wchar_t *description = nullptr;
            if (VerQueryValueW(info, key, (void **)&description, &length) && length > 1 && description[0]) {
                fp_narrow(description, out, outLength);
                free(info);
                return;
            }
        }
        free(info);
    }
    // No description: the file name without ".exe".
    wchar_t stem[MAX_PATH];
    wcsncpy_s(stem, exe, _TRUNCATE);
    wchar_t *dot = wcsrchr(stem, L'.');
    if (dot) *dot = 0;
    fp_narrow(stem, out, outLength);
}

int32_t fp_audio_apps(FPAudioApp *apps, int32_t max) {
    IMMDevice *device = nullptr;
    IAudioSessionManager2 *manager = nullptr;
    IAudioSessionEnumerator *sessions = nullptr;
    HRESULT hr = default_output(&device);
    if (SUCCEEDED(hr)) hr = device->Activate(__uuidof(IAudioSessionManager2), CLSCTX_ALL, NULL, (void **)&manager);
    if (SUCCEEDED(hr)) hr = manager->GetSessionEnumerator(&sessions);
    int sessionCount = 0;
    if (SUCCEEDED(hr)) sessions->GetCount(&sessionCount);

    // A snapshot of every process, for finding each session's app.
    int processCapacity = 1024, processCount = 0;
    ProcessEntry *processes = (ProcessEntry *)malloc(sizeof(ProcessEntry) * processCapacity);
    HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snapshot != INVALID_HANDLE_VALUE) {
        PROCESSENTRY32W entry = {sizeof(entry)};
        for (BOOL more = Process32FirstW(snapshot, &entry); more; more = Process32NextW(snapshot, &entry)) {
            if (processCount == processCapacity) {
                processCapacity *= 2;
                processes = (ProcessEntry *)realloc(processes, sizeof(ProcessEntry) * processCapacity);
            }
            ProcessEntry &p = processes[processCount++];
            p.pid = entry.th32ProcessID;
            p.parent = entry.th32ParentProcessID;
            wcsncpy_s(p.exe, entry.szExeFile, _TRUNCATE);
        }
        CloseHandle(snapshot);
    }

    DWORD own = GetCurrentProcessId();
    int32_t count = 0;
    for (int i = 0; i < sessionCount && count < max; i++) {
        IAudioSessionControl *control = nullptr;
        IAudioSessionControl2 *control2 = nullptr;
        if (FAILED(sessions->GetSession(i, &control))) continue;
        if (FAILED(control->QueryInterface(__uuidof(IAudioSessionControl2), (void **)&control2))) {
            fp_release(control);
            continue;
        }
        DWORD pid = 0;
        AudioSessionState state = AudioSessionStateInactive;
        bool usable = control2->IsSystemSoundsSession() != S_OK && control2->GetProcessId(&pid) == S_OK && pid != 0 && pid != own;
        control2->GetState(&state);
        fp_release(control2);
        fp_release(control);
        if (!usable) continue;

        HANDLE process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
        if (!process) continue;
        wchar_t path[MAX_PATH];
        DWORD pathLength = MAX_PATH;
        BOOL named = QueryFullProcessImageNameW(process, 0, path, &pathLength);
        CloseHandle(process);
        if (!named) continue;
        const wchar_t *slash = wcsrchr(path, L'\\');
        wchar_t exe[MAX_PATH];
        wcsncpy_s(exe, slash ? slash + 1 : path, _TRUNCATE);
        CharLowerW(exe);
        char exeUTF8[260];
        fp_narrow(exe, exeUTF8, sizeof(exeUTF8));

        // One entry per app, however many sessions and processes it has.
        FPAudioApp *existing = nullptr;
        for (int32_t j = 0; j < count; j++)
            if (strcmp(apps[j].exe, exeUTF8) == 0) existing = &apps[j];
        if (existing) {
            if (state == AudioSessionStateActive) existing->active = 1;
            continue;
        }
        FPAudioApp &app = apps[count++];
        memset(&app, 0, sizeof(app));
        app.pid = root_process(pid, processes, processCount);
        app.active = state == AudioSessionStateActive;
        strncpy_s(app.exe, exeUTF8, _TRUNCATE);
        display_name(path, exe, app.name, sizeof(app.name));
    }

    free(processes);
    fp_release(sessions);
    fp_release(manager);
    fp_release(device);
    return count;
}
