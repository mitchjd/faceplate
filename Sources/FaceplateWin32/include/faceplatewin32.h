// The Windows platform layer's C interface. Swift calls these; the C++ behind them calls Win32, Direct3D 11,
// DirectComposition and WASAPI. Nothing here decides what is shown: FaceplateCore's DeckScene does that, and
// FaceplateWindows passes its items in.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: App

/// Call once at launch. Returns 0 when another Faceplate is already running; that one is told to show its
/// deck, and this one should exit.
int32_t fp_init(void);
/// Runs the message loop until fp_quit.
void fp_run(void);
void fp_quit(void);
/// A warning message box.
void fp_alert(const char *title, const char *text);
/// A message box with news, not a warning.
void fp_inform(const char *title, const char *text);
/// Seconds on a steady clock.
double fp_now(void);

// MARK: Deck window

/// A window rectangle in device-independent pixels (1/96 inch) with y growing down. A monitor's position
/// is divided by that monitor's own scale.
typedef struct { double x, y, width, height; } FPRect;

typedef struct {
    void *context;
    /// Every tick of the frame clock. `dt` is seconds since the last tick.
    void (*frame)(void *context, double dt);
    /// The user finished moving or resizing the window.
    void (*moved)(void *context);
    /// The tray icon was clicked, or the deck right-clicked: show the menu.
    void (*menu)(void *context);
    /// Faceplate was launched again while running: bring the deck back.
    void (*reopen)(void *context);
} FPCallbacks;

typedef struct FPDeck FPDeck;

/// Creates the deck window, hidden, and the tray icon. Returns NULL and fills `error` on failure.
FPDeck *fp_deck_create(FPRect frame, FPCallbacks callbacks, char *error, int32_t errorLength);
FPRect fp_deck_frame(FPDeck *deck);
void fp_deck_set_frame(FPDeck *deck, FPRect frame);
/// The work area (the screen minus the taskbar) of the monitor holding the deck.
FPRect fp_deck_work_area(FPDeck *deck);
/// The primary monitor's work area, for placing a deck that has never been moved.
FPRect fp_primary_work_area(void);
void fp_deck_set_visible(FPDeck *deck, int32_t visible);
void fp_deck_set_topmost(FPDeck *deck, int32_t topmost);
void fp_deck_set_click_through(FPDeck *deck, int32_t clickThrough);
/// How often `frame` is called.
void fp_deck_set_frame_rate(FPDeck *deck, int32_t framesPerSecond);
/// Pixels per device-independent pixel on the deck's monitor.
double fp_deck_scale(FPDeck *deck);

// MARK: Drawing one frame

/// A rectangle on the deck, 0...1 with the origin at the bottom left.
typedef struct { double x, y, width, height; } FPViewport;
/// One segment: corners in the spectrum's own space, and a color whose alpha is brightness.
typedef struct { float u0, v0, u1, v1, r, g, b, a; } FPCell;
typedef struct { float tilt, glow; int32_t orientation; float corner, hotCore; } FPCellStyle;
typedef struct {
    float background[4];
    int32_t showBackground;
    float bloom, bloomRadius, scanlines, glass;
    /// The whole deck's opacity.
    float opacity;
} FPPost;

/// Returns 0 when there is nothing to draw into, such as a zero-sized window. Skip the frame then.
int32_t fp_frame_begin(FPDeck *deck);
void fp_frame_cells(FPDeck *deck, FPViewport viewport, const FPCell *cells, int32_t count, FPCellStyle style);
/// `texts` holds one label per line. `positions` holds each label's place across the floor, 0...1.
void fp_frame_labels(FPDeck *deck, FPViewport viewport, const char *texts, const double *positions, int32_t count,
                     const float color[4], int32_t orientation);
void fp_frame_end(FPDeck *deck, FPPost post);

// MARK: Tray icon

/// A tiny live spectrum. `lit[i]` rows light in column i; `peak[i]` is the peak cap's row, or -1.
void fp_tray_show_meter(FPDeck *deck, const int32_t *lit, const int32_t *peak, int32_t columns, int32_t rows,
                        const float litColor[4], const float peakColor[4]);
void fp_tray_show_icon(FPDeck *deck);

// MARK: Menus

enum { FP_CHECKED = 1, FP_DISABLED = 2, FP_RADIO = 4 };

/// Menus are built, shown once with fp_menu_popup, and freed by it. Ids must be above 0.
void *fp_menu_create(void);
void fp_menu_item(void *menu, int32_t id, const char *title, int32_t flags);
void fp_menu_separator(void *menu);
/// The submenu belongs to `menu` afterwards.
void fp_menu_submenu(void *menu, const char *title, void *submenu);
/// Shows the menu at the mouse pointer and waits. Returns the chosen id, or 0 when dismissed.
int32_t fp_menu_popup(FPDeck *deck, void *menu);

// MARK: Files

/// The open dialog for a JSON file. Returns 1 and fills `path` (UTF-8) when the user picked one, 0 when they cancelled.
int32_t fp_open_file_dialog(const char *title, char *path, int32_t pathLength);
/// The save dialog, starting from `suggestedName`. Returns 1 and fills `path` when the user picked a place.
int32_t fp_save_file_dialog(const char *title, const char *suggestedName, char *path, int32_t pathLength);

// MARK: Open at Login

int32_t fp_login_item_enabled(void);
/// Returns 0 on failure.
int32_t fp_login_item_set(int32_t enabled);
/// Replaces an Open at Login entry left by NeonDeck, Faceplate's old name, with one for this exe.
/// Returns 1 when there was one.
int32_t fp_login_item_take_over_legacy(void);

// MARK: Audio

typedef struct {
    /// The process to capture, with its children. For a browser this is the main process, whose
    /// child processes play the audio.
    uint32_t pid;
    /// The app is playing sound right now.
    int32_t active;
    /// The executable's file name, lowercased, such as "spotify.exe". It identifies the app across launches.
    char exe[260];
    /// The app's display name, from its version information.
    char name[260];
} FPAudioApp;

/// Apps with an audio session on the default output device, one entry per app. Returns how many were written.
int32_t fp_audio_apps(FPAudioApp *apps, int32_t max);

/// Called on the capture thread with mono samples.
typedef void (*FPSamples)(void *context, const float *mono, int32_t frames);
typedef struct FPCapture FPCapture;

/// Captures what the default output device plays (`pid` 0), or one process and its children.
/// Returns NULL and fills `error` on failure. `sampleRate` receives the capture's rate.
FPCapture *fp_capture_start(uint32_t pid, FPSamples callback, void *context, double *sampleRate,
                            char *error, int32_t errorLength);
/// 0 once the capture has stopped by itself, such as when the output device changed.
int32_t fp_capture_alive(FPCapture *capture);
void fp_capture_stop(FPCapture *capture);

// MARK: Now playing

/// What the system media controls say is playing: the track's title, and the app playing it, such as
/// "Spotify.exe". Returns 1 while a track plays, else 0. A worker thread checks every two seconds; this
/// only reads its last answer, so it's cheap to call often.
int32_t fp_now_playing(char *title, int32_t titleLength, char *app, int32_t appLength);

#ifdef __cplusplus
}
#endif
