// The Windows platform layer's C interface. Swift calls these; the C++ behind them calls Win32, Direct3D 11,
// DirectComposition and WASAPI. Nothing here decides what is shown: NeonCore's DeckScene does that, and
// NeonDeckWindows passes its items in.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// MARK: App

/// Call once at launch. Returns 0 when another NeonDeck is already running; that one is told to show its
/// deck, and this one should exit.
int32_t nw_init(void);
/// Runs the message loop until nw_quit.
void nw_run(void);
void nw_quit(void);
/// A message box.
void nw_alert(const char *title, const char *text);
/// Seconds on a steady clock.
double nw_now(void);

// MARK: Deck window

/// A window rectangle in device-independent pixels (1/96 inch) with y growing down. A monitor's position
/// is divided by that monitor's own scale.
typedef struct { double x, y, width, height; } NWRect;

typedef struct {
    void *context;
    /// Every tick of the frame clock. `dt` is seconds since the last tick.
    void (*frame)(void *context, double dt);
    /// The user finished moving or resizing the window.
    void (*moved)(void *context);
    /// The tray icon was clicked, or the deck right-clicked: show the menu.
    void (*menu)(void *context);
    /// NeonDeck was launched again while running: bring the deck back.
    void (*reopen)(void *context);
} NWCallbacks;

typedef struct NWDeck NWDeck;

/// Creates the deck window, hidden, and the tray icon. Returns NULL and fills `error` on failure.
NWDeck *nw_deck_create(NWRect frame, NWCallbacks callbacks, char *error, int32_t errorLength);
NWRect nw_deck_frame(NWDeck *deck);
void nw_deck_set_frame(NWDeck *deck, NWRect frame);
/// The work area (the screen minus the taskbar) of the monitor holding the deck.
NWRect nw_deck_work_area(NWDeck *deck);
/// The primary monitor's work area, for placing a deck that has never been moved.
NWRect nw_primary_work_area(void);
void nw_deck_set_visible(NWDeck *deck, int32_t visible);
void nw_deck_set_topmost(NWDeck *deck, int32_t topmost);
void nw_deck_set_click_through(NWDeck *deck, int32_t clickThrough);
/// How often `frame` is called.
void nw_deck_set_frame_rate(NWDeck *deck, int32_t framesPerSecond);
/// Pixels per device-independent pixel on the deck's monitor.
double nw_deck_scale(NWDeck *deck);

// MARK: Drawing one frame

/// A rectangle on the deck, 0...1 with the origin at the bottom left.
typedef struct { double x, y, width, height; } NWViewport;
/// One segment: corners in the spectrum's own space, and a color whose alpha is brightness.
typedef struct { float u0, v0, u1, v1, r, g, b, a; } NWCell;
typedef struct { float tilt, glow; int32_t orientation; float corner, hotCore; } NWCellStyle;
typedef struct {
    float background[4];
    int32_t showBackground;
    float bloom, bloomRadius, scanlines, glass;
    /// The whole deck's opacity.
    float opacity;
} NWPost;

/// Returns 0 when there is nothing to draw into, such as a zero-sized window. Skip the frame then.
int32_t nw_frame_begin(NWDeck *deck);
void nw_frame_cells(NWDeck *deck, NWViewport viewport, const NWCell *cells, int32_t count, NWCellStyle style);
/// `texts` holds one label per line. `positions` holds each label's place across the floor, 0...1.
void nw_frame_labels(NWDeck *deck, NWViewport viewport, const char *texts, const double *positions, int32_t count,
                     const float color[4], int32_t orientation);
void nw_frame_end(NWDeck *deck, NWPost post);

// MARK: Tray icon

/// A tiny live spectrum. `lit[i]` rows light in column i; `peak[i]` is the peak cap's row, or -1.
void nw_tray_show_meter(NWDeck *deck, const int32_t *lit, const int32_t *peak, int32_t columns, int32_t rows,
                        const float litColor[4], const float peakColor[4]);
void nw_tray_show_icon(NWDeck *deck);

// MARK: Menus

enum { NW_CHECKED = 1, NW_DISABLED = 2, NW_RADIO = 4 };

/// Menus are built, shown once with nw_menu_popup, and freed by it. Ids must be above 0.
void *nw_menu_create(void);
void nw_menu_item(void *menu, int32_t id, const char *title, int32_t flags);
void nw_menu_separator(void *menu);
/// The submenu belongs to `menu` afterwards.
void nw_menu_submenu(void *menu, const char *title, void *submenu);
/// Shows the menu at the mouse pointer and waits. Returns the chosen id, or 0 when dismissed.
int32_t nw_menu_popup(NWDeck *deck, void *menu);

// MARK: Open at Login

int32_t nw_login_item_enabled(void);
/// Returns 0 on failure.
int32_t nw_login_item_set(int32_t enabled);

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
} NWAudioApp;

/// Apps with an audio session on the default output device, one entry per app. Returns how many were written.
int32_t nw_audio_apps(NWAudioApp *apps, int32_t max);

/// Called on the capture thread with mono samples.
typedef void (*NWSamples)(void *context, const float *mono, int32_t frames);
typedef struct NWCapture NWCapture;

/// Captures what the default output device plays (`pid` 0), or one process and its children.
/// Returns NULL and fills `error` on failure. `sampleRate` receives the capture's rate.
NWCapture *nw_capture_start(uint32_t pid, NWSamples callback, void *context, double *sampleRate,
                            char *error, int32_t errorLength);
/// 0 once the capture has stopped by itself, such as when the output device changed.
int32_t nw_capture_alive(NWCapture *capture);
void nw_capture_stop(NWCapture *capture);

// MARK: Now playing

/// What the system media controls say is playing: the track's title, and the app playing it, such as
/// "Spotify.exe". Returns 1 while a track plays, else 0. A worker thread checks every two seconds; this
/// only reads its last answer, so it's cheap to call often.
int32_t nw_now_playing(char *title, int32_t titleLength, char *app, int32_t appLength);

#ifdef __cplusplus
}
#endif
