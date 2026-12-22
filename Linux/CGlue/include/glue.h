// What Swift cannot call in C as it is: functions with "..." and macros.
// One small function each, nothing more.
#ifndef JUKEBOX_GLUE_H
#define JUKEBOX_GLUE_H

#include <adwaita.h>
#include <gst/gst.h>

// The keyring (libsecret's calls take attribute lists as "...").
// jb_secret_load's answer is the caller's, freed with g_free; NULL with
// `failed` false is no such item, with it true a keyring that did not answer,
// with `locked` true an item its listener chose not to unlock.
// Whether the desktop has a keyring at all (GNOME Keyring, KWallet): a
// bare Hyprland or XFCE may have none, and asking one that is not there
// waits out D-Bus's 25 seconds.
gboolean jb_secret_available(void);
gboolean jb_secret_store(const char *account, const char *json);
char *jb_secret_load(const char *account, gboolean *failed, gboolean *locked);
void jb_secret_clear(const char *account);

// g_object_set, one property of each kind used.
void jb_set_string(gpointer object, const char *name, const char *value);
void jb_set_double(gpointer object, const char *name, double value);
void jb_set_int(gpointer object, const char *name, int value);
void jb_set_bool(gpointer object, const char *name, gboolean value);
void jb_set_object(gpointer object, const char *name, gpointer value);

double jb_get_double(gpointer object, const char *name);

// pulsesink's stream named as the app: its name and id, the icon and the
// role GNOME's sound settings and the shell show it by.
void jb_pulse_name(GstElement *sink, const char *name, const char *app_id);
// `changed` on the main loop whenever `object`'s "volume" changes, from
// whichever thread GStreamer says it on.
typedef void (*JbVolumeChanged)(gpointer data);
void jb_watch_volume(gpointer object, JbVolumeChanged changed, gpointer data);

// GStreamer's message macros.
GstMessageType jb_message_type(GstMessage *message);
gboolean jb_message_is_from(GstMessage *message, gpointer object);
// The error's text; the caller's, freed with g_free.
char *jb_message_error(GstMessage *message);
gint64 jb_seconds(double seconds);
double jb_from_nanoseconds(gint64 nanoseconds);

// The window's breakpoints: what folds, and what goes, when it is narrow
// (an AdwBreakpoint's setter takes a GValue, whose types are macros). One
// breakpoint applies at a time, the last added that matches.
AdwBreakpoint *jb_breakpoint(GtkWidget *window, const char *condition);
void jb_breakpoint_set(AdwBreakpoint *breakpoint, gpointer object, const char *property, gboolean value);

// A click with the secondary button, with where it was: the gesture's
// arguments are doubles, which a Swift closure connected as a signal cannot
// take. `destroy` frees `data` when the widget goes.
typedef void (*JbPointHandler)(double x, double y, gpointer data);
void jb_on_secondary_click(GtkWidget *widget, JbPointHandler handler, gpointer data, GDestroyNotify destroy);
typedef void (*JbRowClick)(int toggle, int extend, gpointer data);
void jb_on_row_click(GtkWidget *widget, JbRowClick handler, gpointer data, GDestroyNotify destroy);
typedef void (*JbPathHandler)(const char *path, gpointer data);
void jb_choose_picture(GtkWindow *parent, const char *title, JbPathHandler handler, gpointer data, GDestroyNotify destroy);
guchar *jb_jpeg_from_file(const char *path, int side, gsize *length);
// A horizontal GtkScrolledWindow scrolled by dragging with the mouse, and
// thrown with a little momentum when let go. A press that hardly moves is
// still a click on what it is over.
void jb_drag_to_scroll(GtkWidget *scrolled);
// What a screen reader calls a widget: a button of only a symbol has no
// words of its own, and gtk_accessible_update_property is variadic, which
// Swift cannot call.
void jb_accessible_label(GtkWidget *widget, const char *label);
// A popover's arrow at a point of its parent.
void jb_popover_point_to(GtkWidget *popover, double x, double y);
// A list's row that can be dragged onto another row of its list: `moved`
// gets the dragged row's place and the place of the row it was dropped on,
// each as `place` says it at that moment (a list reuses its rows).
typedef int (*JbRowPlace)(gpointer data);
typedef void (*JbRowMoved)(int from, int to, gpointer data);
void jb_reorderable_row(GtkWidget *row, JbRowPlace place, JbRowMoved moved, gpointer data, GDestroyNotify destroy);

// The brand's drawings (drawing.c). A Gaussian blur of `sigma` pixels over
// an ARGB32 image surface's bytes, in place.
void jb_blur(unsigned char *data, int width, int height, int stride, double sigma);
// A widget that shows `texture` at (x, y, width, height) of its own points,
// which may reach past its box. `width` by `height` points; in less width,
// down to `min_width`, all of it smaller.
GtkWidget *jb_drawing_new(int width, int height, int min_width);
// The drawing's own size changed (Now Playing's sleeve follows its room).
void jb_drawing_resize(GtkWidget *widget, int width, int height, int min_width);
void jb_drawing_set(GtkWidget *widget, GdkTexture *texture, double x, double y, double width, double height);
// Now Playing in motion: one clock turns every record (start; stop, coasting
// to rest when `coasts`). A drawing given a label turns it about its middle
// at `degrees_per_second`, between the drawing and `over`. The land
// (JbLand) lies under the room, its band starting `above` points over the
// middle of `anchor` (the title), turned about a pin `pin` points right of
// its middle, `oval` per cent wider than tall, at `degrees_per_second`
// from `phase`; a new `radius` slides there in 0.6 s when `slides`.
void jb_turn_start(void);
void jb_turn_stop(gboolean coasts);
void jb_drawing_set_label(GtkWidget *widget, GdkTexture *label, double x, double y, double side, GdkTexture *over,
                          double degrees_per_second);
GtkWidget *jb_land_new(GtkWidget *anchor, double above);
void jb_land_set(GtkWidget *widget, GdkTexture *land, double diameter, double center_x, double pin, double oval,
                 double phase, double degrees_per_second);
// The grooves played: `count` pairs of radius and line width, in `rgb`.
void jb_land_set_played(GtkWidget *widget, const double *rings, int count, guint32 rgb);
void jb_land_set_radius(GtkWidget *widget, double radius, gboolean slides);

// A line of the player bar's song that fades where its column cuts it and,
// under the pointer, slides to show its end (marquee.c). A follower (the
// line's links, laid over it) moves with its `leader`; NULL for a leader.
GtkWidget *jb_marquee_new(GtkWidget *child, GtkWidget *leader);
// The pointer over the song or gone from it.
void jb_marquee_hover(GtkWidget *widget, gboolean on);

// A Chromecast (cast.c): TLS to the receiver with GIO, its own certificate
// accepted; every callback on GLib's main loop. `received` gets the bytes as
// they come, and NULL once, when the connection closed or failed. After
// jb_cast_close nothing more is called.
typedef struct JbCast JbCast;
typedef void (*JbCastReceived)(const guint8 *bytes, gsize length, gpointer data);
JbCast *jb_cast_connect(const char *host, guint16 port, JbCastReceived received, gpointer data);
void jb_cast_send(JbCast *cast, const guint8 *bytes, gsize length);
void jb_cast_close(JbCast *cast);
// A websocket (socket.c), libsoup's: RemoteControl's commands. `received`
// gets each text message, and NULL once, when it closed or failed. After
// jb_socket_close nothing more is called.
typedef struct JbSocket JbSocket;
typedef void (*JbSocketReceived)(const char *text, gpointer data);
JbSocket *jb_socket_connect(const char *url, JbSocketReceived received, gpointer data);
void jb_socket_send(JbSocket *socket, const char *text);
void jb_socket_close(JbSocket *socket);
// Chromecasts (`type` "_googlecast._tcp") or Sonos speakers ("_sonos._tcp")
// on the network, through Avahi on the system bus. `service` is the mDNS
// name, the key of a removal; `id` and `name` are the TXT record's id= and
// fn= (else the service name). Nothing is called without Avahi.
typedef struct JbAvahi JbAvahi;
typedef void (*JbCastFound)(const char *service, const char *id, const char *name, const char *host,
                            guint16 port, gboolean removed, gpointer data);
JbAvahi *jb_avahi_browse(const char *type, JbCastFound found, gpointer data);
void jb_avahi_stop(JbAvahi *avahi);
// SSDP (ssdp.c): M-SEARCHes to 239.255.255.250:1900 and every answer's text
// and sender's address to `received`, on the main loop, while a search
// waits for answers (its MX and a second). NULL without a socket. After
// jb_ssdp_close nothing more is called.
typedef struct JbSsdp JbSsdp;
typedef void (*JbSsdpReceived)(const char *text, const char *from, gpointer data);
JbSsdp *jb_ssdp_open(JbSsdpReceived received, gpointer data);
void jb_ssdp_search(JbSsdp *ssdp, const char *message, int wait);
void jb_ssdp_close(JbSsdp *ssdp);

// MPRIS: how GNOME's own media controls (the clock's menu, the lock
// screen, the keyboard's media keys) see and steer a player. D-Bus by hand
// is C's work; Swift gives the state and gets the commands.
typedef enum {
    JB_MPRIS_PLAY_PAUSE, JB_MPRIS_PLAY, JB_MPRIS_PAUSE, JB_MPRIS_NEXT, JB_MPRIS_PREVIOUS,
    JB_MPRIS_STOP, JB_MPRIS_SEEK_BY, JB_MPRIS_SEEK_TO, JB_MPRIS_RAISE, JB_MPRIS_QUIT
} JbMprisCommand;
// `microseconds`: for SEEK_BY the step, for SEEK_TO the place.
typedef void (*JbMprisHandler)(JbMprisCommand command, gint64 microseconds);
// Volume set by a client (0...1, the listener's volume).
typedef void (*JbMprisVolumeHandler)(double volume);
void jb_mpris_start(JbMprisHandler handler, JbMprisVolumeHandler volume);
// The listener's volume, told to clients when it changed.
void jb_mpris_set_volume(double volume);
// What plays now; NULL title for nothing. `position` in microseconds, as
// MPRIS counts; asked for again whenever a client reads Position.
void jb_mpris_update(const char *status, const char *track_id, const char *title, const char *artist,
                     const char *album, const char *art_url, gint64 length, gboolean can_next,
                     gboolean can_previous);
void jb_mpris_set_position(gint64 position, gboolean seeked);

// The background portal's RequestBackground: a Flatpak asks to go on
// without a window (the music after the window closed), so GNOME lists it
// under Background Apps rather than ending it. Fire and forget.
void jb_request_background(const char *reason);

#endif
