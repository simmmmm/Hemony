// What the brand's drawings need of C (Linux/App/Drawings.swift): a blur,
// which cairo lacks, and a widget that shows a drawing past its own box, as
// the sleeve's shadows fall on the page (docs/BRAND.md).
#include "glue.h"
#include <math.h>

// One box over `n` pixels `step` bytes apart, its radius `r`, with what lies
// outside the line counted as clear. `sums` holds (n + 1) * 4.
static void box_line(guint8 *line, int n, int step, int r, guint32 *sums) {
    for (int c = 0; c < 4; c++) sums[c] = 0;
    for (int i = 0; i < n; i++)
        for (int c = 0; c < 4; c++) sums[(i + 1) * 4 + c] = sums[i * 4 + c] + line[i * step + c];
    int width = 2 * r + 1;
    for (int i = 0; i < n; i++) {
        int low = MAX(i - r, 0), high = MIN(i + r + 1, n);
        for (int c = 0; c < 4; c++)
            line[i * step + c] = (guint8)((sums[high * 4 + c] - sums[low * 4 + c] + width / 2) / width);
    }
}

// Three boxes make a Gaussian of `sigma` to within a level or two, in time
// that does not grow with the radius. The widths are the W3C's "boxes for
// Gauss": three passes, each of variance sigma² / 3.
void jb_blur(unsigned char *data, int width, int height, int stride, double sigma) {
    if (sigma <= 0 || width <= 0 || height <= 0) return;
    double ideal = sqrt(4 * sigma * sigma + 1);
    int lower = (int)floor(ideal);
    if (lower % 2 == 0) lower--;
    int upper = lower + 2;
    int lowerCount = (int)round((12 * sigma * sigma - 3.0 * lower * lower - 12.0 * lower - 9) / (-4.0 * lower - 4));
    guint32 *sums = g_new(guint32, (MAX(width, height) + 1) * 4);
    for (int pass = 0; pass < 3; pass++) {
        int r = ((pass < lowerCount ? lower : upper) - 1) / 2;
        if (r < 1) continue;
        for (int y = 0; y < height; y++) box_line(data + (gsize)y * stride, width, 4, r, sums);
        for (int x = 0; x < width; x++) box_line(data + x * 4, height, stride, r, sums);
    }
    g_free(sums);
}

// A texture shown in a rect of the widget's own points, which may reach past
// its allocation: GTK draws a widget's content unclipped unless it says
// otherwise, as it does a CSS box-shadow. Its natural size is `width` by
// `height`; given less width (a narrow window), down to `min_width`, the
// whole drawing shrinks with it, height for width, rather than widen the
// window. Decoration: hidden from screen readers.
struct _JbDrawing {
    GtkWidget parent;
    GdkTexture *texture;
    graphene_rect_t bounds;
    int width, height, min_width;
};

G_DECLARE_FINAL_TYPE(JbDrawing, jb_drawing, JB, DRAWING, GtkWidget)
G_DEFINE_FINAL_TYPE(JbDrawing, jb_drawing, GTK_TYPE_WIDGET)

static double jb_drawing_fit(JbDrawing *self, int width) {
    return self->width > 0 && width >= 0 && width < self->width ? (double)width / self->width : 1;
}

static GtkSizeRequestMode jb_drawing_request_mode(GtkWidget *widget) { return GTK_SIZE_REQUEST_HEIGHT_FOR_WIDTH; }

static void jb_drawing_measure(GtkWidget *widget, GtkOrientation orientation, int for_size,
                               int *minimum, int *natural, int *minimum_baseline, int *natural_baseline) {
    JbDrawing *self = JB_DRAWING(widget);
    if (orientation == GTK_ORIENTATION_HORIZONTAL) {
        *minimum = self->min_width;
        *natural = self->width;
    } else {
        *minimum = *natural = (int)ceil(self->height * jb_drawing_fit(self, for_size));
    }
}

// The label turning over it, when it has one (below).
static void jb_turning_snapshot(GtkWidget *widget, const graphene_rect_t *bounds, GtkSnapshot *snapshot);

static void jb_drawing_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    JbDrawing *self = JB_DRAWING(widget);
    if (!self->texture) return;
    double fit = jb_drawing_fit(self, gtk_widget_get_width(widget));
    gtk_snapshot_save(snapshot);
    gtk_snapshot_scale(snapshot, fit, fit);
    gtk_snapshot_append_texture(snapshot, self->texture, &self->bounds);
    jb_turning_snapshot(widget, &self->bounds, snapshot);
    gtk_snapshot_restore(snapshot);
}

static void jb_drawing_dispose(GObject *object) {
    g_clear_object(&JB_DRAWING(object)->texture);
    G_OBJECT_CLASS(jb_drawing_parent_class)->dispose(object);
}

static void jb_drawing_class_init(JbDrawingClass *klass) {
    G_OBJECT_CLASS(klass)->dispose = jb_drawing_dispose;
    GTK_WIDGET_CLASS(klass)->get_request_mode = jb_drawing_request_mode;
    GTK_WIDGET_CLASS(klass)->measure = jb_drawing_measure;
    GTK_WIDGET_CLASS(klass)->snapshot = jb_drawing_snapshot;
    gtk_widget_class_set_accessible_role(GTK_WIDGET_CLASS(klass), GTK_ACCESSIBLE_ROLE_PRESENTATION);
}

static void jb_drawing_init(JbDrawing *self) {}

GtkWidget *jb_drawing_new(int width, int height, int min_width) {
    JbDrawing *self = g_object_new(jb_drawing_get_type(), NULL);
    self->width = width;
    self->height = height;
    self->min_width = MIN(min_width, width);
    return GTK_WIDGET(self);
}

void jb_drawing_resize(GtkWidget *widget, int width, int height, int min_width) {
    JbDrawing *self = JB_DRAWING(widget);
    self->width = width;
    self->height = height;
    self->min_width = MIN(min_width, width);
    gtk_widget_queue_resize(widget);
}

void jb_drawing_set(GtkWidget *widget, GdkTexture *texture, double x, double y, double width, double height) {
    JbDrawing *self = JB_DRAWING(widget);
    g_set_object(&self->texture, texture);
    graphene_rect_init(&self->bounds, x, y, width, height);
    gtk_widget_queue_draw(widget);
}

// ---- Now Playing in motion (Linux/App/PlayerBar.swift, NowPlayingPage) ----
//
// One clock turns every record, as the iPhone's RecordClock: seconds turned
// at full speed; a stop coasts to rest over 0.8 s, evenly slower. A
// drawing's turning part reads it at its own speed (the label 36° a second,
// the land the same). Frames come from the widget's frame clock, at most 30
// a second, and only while something moves and the widget is mapped: at
// rest, or with the room closed, nothing is drawn again.

#define JB_COAST 0.8
#define JB_FPS 30.0

static double turn_base = 0;     // turned until the last start or stop
static gint64 turn_since = 0;    // when it began to turn, µs; 0: not turning
static gint64 coast_start = 0;   // when it began to coast, µs; 0: not coasting
static GSList *turning_widgets = NULL;

static double jb_turned_at(gint64 now) {
    if (turn_since) return turn_base + MAX(0, (now - turn_since) / 1e6);
    if (coast_start) {
        double t = MIN(MAX(0, (now - coast_start) / 1e6), JB_COAST);
        return turn_base + t - t * t / (2 * JB_COAST);
    }
    return turn_base;
}

static gboolean jb_turn_moving(gint64 now) {
    return turn_since || (coast_start && now - coast_start < (gint64)(JB_COAST * 1e6));
}

static void jb_wake(GtkWidget *widget);

void jb_turn_start(void) {
    if (turn_since) return;
    gint64 now = g_get_monotonic_time();
    turn_base = jb_turned_at(now);
    coast_start = 0;
    turn_since = now;
    for (GSList *l = turning_widgets; l; l = l->next) jb_wake(l->data);
}

void jb_turn_stop(gboolean coasts) {
    gint64 now = g_get_monotonic_time();
    gboolean was = turn_since != 0;
    turn_base = jb_turned_at(now);
    turn_since = 0;
    coast_start = was && coasts ? now : 0;
}

// The widgets that turn something keep a tick callback while it moves.
typedef struct {
    guint tick;
    gint64 drawn;   // frame time of the last frame asked for
    gint64 slide;   // when the land's slide began, µs; 0: none
} JbMotion;

static gboolean jb_motion_busy(JbMotion *m, gint64 now);

static gboolean jb_tick(GtkWidget *widget, GdkFrameClock *clock, gpointer data) {
    JbMotion *m = data;
    gint64 now = g_get_monotonic_time();
    if (!jb_motion_busy(m, now)) {
        m->tick = 0;
        gtk_widget_queue_draw(widget);   // the last frame, at rest
        return G_SOURCE_REMOVE;
    }
    gint64 frame = gdk_frame_clock_get_frame_time(clock);
    if (frame - m->drawn >= (gint64)(1e6 / JB_FPS) - 2000) {
        m->drawn = frame;
        gtk_widget_queue_draw(widget);
    }
    return G_SOURCE_CONTINUE;
}

static gboolean jb_motion_busy(JbMotion *m, gint64 now) {
    return jb_turn_moving(now) || (m->slide && now - m->slide < 600000);
}

static JbMotion *jb_motion(GtkWidget *widget);

static void jb_wake(GtkWidget *widget) {
    JbMotion *m = jb_motion(widget);
    if (!m || m->tick || !gtk_widget_get_mapped(widget)) return;
    if (!jb_motion_busy(m, g_get_monotonic_time())) return;
    m->tick = gtk_widget_add_tick_callback(widget, jb_tick, m, NULL);
}

static void jb_motion_unmap(GtkWidget *widget, JbMotion *m) {
    if (m->tick) gtk_widget_remove_tick_callback(widget, m->tick);
    m->tick = 0;
}

// Eased from 0 to 1, as SwiftUI's easeInOut near enough.
static double jb_ease(double t) {
    t = CLAMP(t, 0, 1);
    return t * t * (3 - 2 * t);
}

// ---- The sleeve's drawing, its label turning ----
// JbDrawing above, given a label and what lies over it: the drawing is
// then the record and its shadows, the label turns over it about its own
// middle, and `over` (the sheen and the sleeve) lies on top, still.
typedef struct {
    GdkTexture *label, *over;
    graphene_rect_t label_bounds;
    double degrees_per_second;
    JbMotion motion;
} JbTurning;

static GQuark jb_turning_quark(void) { return g_quark_from_static_string("jb-turning"); }

static JbTurning *jb_turning(GtkWidget *widget) { return g_object_get_qdata(G_OBJECT(widget), jb_turning_quark()); }

static JbMotion *jb_land_motion(GtkWidget *widget);

static JbMotion *jb_motion(GtkWidget *widget) {
    JbTurning *t = jb_turning(widget);
    return t ? &t->motion : jb_land_motion(widget);
}

static void jb_turning_free(gpointer data) {
    JbTurning *t = data;
    g_clear_object(&t->label);
    g_clear_object(&t->over);
    g_free(t);
}

static void jb_turning_mapped(GtkWidget *widget, gpointer data) { jb_wake(widget); }
static void jb_turning_unmapped(GtkWidget *widget, gpointer data) { jb_motion_unmap(widget, data); }
static void jb_turning_gone(gpointer data, GObject *gone) { turning_widgets = g_slist_remove(turning_widgets, gone); }

void jb_drawing_set_label(GtkWidget *widget, GdkTexture *label, double x, double y, double side, GdkTexture *over,
                          double degrees_per_second) {
    JbTurning *t = jb_turning(widget);
    if (!t) {
        t = g_new0(JbTurning, 1);
        g_object_set_qdata_full(G_OBJECT(widget), jb_turning_quark(), t, jb_turning_free);
        g_signal_connect(widget, "map", G_CALLBACK(jb_turning_mapped), t);
        g_signal_connect(widget, "unmap", G_CALLBACK(jb_turning_unmapped), &t->motion);
        turning_widgets = g_slist_prepend(turning_widgets, widget);
        g_object_weak_ref(G_OBJECT(widget), jb_turning_gone, NULL);
    }
    g_set_object(&t->label, label);
    g_set_object(&t->over, over);
    graphene_rect_init(&t->label_bounds, x, y, side, side);
    t->degrees_per_second = degrees_per_second;
    gtk_widget_queue_draw(widget);
    jb_wake(widget);
}

static void jb_turning_snapshot(GtkWidget *widget, const graphene_rect_t *bounds, GtkSnapshot *snapshot) {
    JbTurning *t = jb_turning(widget);
    if (!t) return;
    if (t->label) {
        graphene_rect_t *b = &t->label_bounds;
        double angle = fmod(jb_turned_at(g_get_monotonic_time()) * t->degrees_per_second, 360);
        gtk_snapshot_save(snapshot);
        gtk_snapshot_translate(snapshot, &GRAPHENE_POINT_INIT(b->origin.x + b->size.width / 2, b->origin.y + b->size.height / 2));
        gtk_snapshot_rotate(snapshot, angle);
        gtk_snapshot_append_texture(snapshot, t->label,
                                    &GRAPHENE_RECT_INIT(-b->size.width / 2, -b->size.height / 2, b->size.width, b->size.height));
        gtk_snapshot_restore(snapshot);
    }
    if (t->over) gtk_snapshot_append_texture(snapshot, t->over, bounds);
}

// ---- The land: the album's side as a record far larger than the room ----
// Its bitmap, and the grooves played a tone lighter over it (drawn as
// circles here, not a second bitmap the size of the land), turned about a pin
// off its centre and made a little oval (RecordMotion, RecordWarp), its
// centre where the playing song's band starts just above the title
// (LandGeometry.centerY): the anchor is read from the title's widget each
// frame, so the land follows the layout. A new song moves it on one band
// in 0.6 s, eased.
struct _JbLand {
    GtkWidget parent;
    GdkTexture *land;
    double *played;               // the grooves played: radius and width, pairs
    int played_count;
    GdkRGBA lit;
    double diameter, center_x, pin, oval, phase, degrees_per_second, above;
    double radius_from, radius;   // the band's start, from the centre, before and after a slide
    GtkWidget *anchor;            // the title (weak)
    JbMotion motion;
};

G_DECLARE_FINAL_TYPE(JbLand, jb_land, JB, LAND, GtkWidget)
G_DEFINE_FINAL_TYPE(JbLand, jb_land, GTK_TYPE_WIDGET)

static JbMotion *jb_land_motion(GtkWidget *widget) { return JB_IS_LAND(widget) ? &JB_LAND(widget)->motion : NULL; }

static void jb_land_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    JbLand *self = JB_LAND(widget);
    if (!self->land || !self->anchor || self->diameter <= 0) return;
    graphene_point_t title;
    if (!gtk_widget_compute_point(self->anchor, widget, &GRAPHENE_POINT_INIT(gtk_widget_get_width(self->anchor) / 2.0, 0), &title))
        return;
    gint64 now = g_get_monotonic_time();
    double r = self->radius;
    if (self->motion.slide) {
        double k = jb_ease((now - self->motion.slide) / 600000.0);
        r = self->radius_from + (self->radius - self->radius_from) * k;
        if (k >= 1) self->motion.slide = 0;
    }
    double ax = title.x, ay = title.y - self->above;
    double dx = ax - self->center_x;
    double cy = ay + sqrt(MAX(0, r * r - dx * dx));
    double angle = fmod(jb_turned_at(now) * self->degrees_per_second + self->phase, 360);
    double d = self->diameter;
    graphene_rect_t whole = GRAPHENE_RECT_INIT(-d / 2, -d / 2, d, d);
    gtk_snapshot_push_clip(snapshot, &GRAPHENE_RECT_INIT(0, 0, gtk_widget_get_width(widget), gtk_widget_get_height(widget)));
    gtk_snapshot_save(snapshot);
    // About the pin: the record's middle sits at (cx, cy), the pin `pin`
    // to its right, and the land is made oval before it turns.
    gtk_snapshot_translate(snapshot, &GRAPHENE_POINT_INIT(self->center_x + self->pin, cy));
    gtk_snapshot_rotate(snapshot, angle);
    gtk_snapshot_translate(snapshot, &GRAPHENE_POINT_INIT(-self->pin, 0));
    gtk_snapshot_scale(snapshot, 1 + self->oval / 100, 1 - self->oval / 100);
    gtk_snapshot_append_texture(snapshot, self->land, &whole);
    for (int i = 0; i < self->played_count; i++) {
        double r = self->played[2 * i] + self->played[2 * i + 1] / 2, w = self->played[2 * i + 1];
        GskRoundedRect ring;
        gsk_rounded_rect_init_from_rect(&ring, &GRAPHENE_RECT_INIT(-r, -r, 2 * r, 2 * r), r);
        float widths[4] = {w, w, w, w};
        GdkRGBA colors[4] = {self->lit, self->lit, self->lit, self->lit};
        gtk_snapshot_append_border(snapshot, &ring, widths, colors);
    }
    gtk_snapshot_restore(snapshot);
    gtk_snapshot_pop(snapshot);
}

static void jb_land_dispose(GObject *object) {
    JbLand *self = JB_LAND(object);
    g_clear_object(&self->land);
    g_clear_pointer(&self->played, g_free);
    g_clear_weak_pointer(&self->anchor);
    G_OBJECT_CLASS(jb_land_parent_class)->dispose(object);
}

static void jb_land_unmap(GtkWidget *widget) {
    jb_motion_unmap(widget, &JB_LAND(widget)->motion);
    GTK_WIDGET_CLASS(jb_land_parent_class)->unmap(widget);
}

static void jb_land_map(GtkWidget *widget) {
    GTK_WIDGET_CLASS(jb_land_parent_class)->map(widget);
    jb_wake(widget);
}

static void jb_land_class_init(JbLandClass *klass) {
    G_OBJECT_CLASS(klass)->dispose = jb_land_dispose;
    GTK_WIDGET_CLASS(klass)->snapshot = jb_land_snapshot;
    GTK_WIDGET_CLASS(klass)->map = jb_land_map;
    GTK_WIDGET_CLASS(klass)->unmap = jb_land_unmap;
    gtk_widget_class_set_accessible_role(GTK_WIDGET_CLASS(klass), GTK_ACCESSIBLE_ROLE_PRESENTATION);
}

static void jb_land_init(JbLand *self) {
    gtk_widget_set_can_target(GTK_WIDGET(self), FALSE);
}

static void jb_land_gone(gpointer data, GObject *gone) { turning_widgets = g_slist_remove(turning_widgets, gone); }

GtkWidget *jb_land_new(GtkWidget *anchor, double above) {
    JbLand *self = g_object_new(jb_land_get_type(), NULL);
    g_set_weak_pointer(&self->anchor, anchor);
    self->above = above;
    turning_widgets = g_slist_prepend(turning_widgets, self);
    g_object_weak_ref(G_OBJECT(self), jb_land_gone, NULL);
    return GTK_WIDGET(self);
}

void jb_land_set(GtkWidget *widget, GdkTexture *land, double diameter, double center_x, double pin, double oval,
                 double phase, double degrees_per_second) {
    JbLand *self = JB_LAND(widget);
    g_set_object(&self->land, land);
    self->diameter = diameter;
    self->center_x = center_x;
    self->pin = pin;
    self->oval = oval;
    self->phase = phase;
    self->degrees_per_second = degrees_per_second;
    gtk_widget_queue_draw(widget);
}

void jb_land_set_played(GtkWidget *widget, const double *rings, int count, guint32 rgb) {
    JbLand *self = JB_LAND(widget);
    g_free(self->played);
    self->played = count > 0 ? g_memdup2(rings, sizeof(double) * 2 * count) : NULL;
    self->played_count = MAX(count, 0);
    self->lit = (GdkRGBA){((rgb >> 16) & 0xFF) / 255.0f, ((rgb >> 8) & 0xFF) / 255.0f, (rgb & 0xFF) / 255.0f, 1};
    gtk_widget_queue_draw(widget);
}

void jb_land_set_radius(GtkWidget *widget, double radius, gboolean slides) {
    JbLand *self = JB_LAND(widget);
    if (radius == self->radius) return;
    gint64 now = g_get_monotonic_time();
    // From wherever a slide under way has got to.
    double from = self->radius;
    if (self->motion.slide) from = self->radius_from + (self->radius - self->radius_from) * jb_ease((now - self->motion.slide) / 600000.0);
    self->radius_from = from;
    self->radius = radius;
    self->motion.slide = slides && from > 0 ? now : 0;
    gtk_widget_queue_draw(widget);
    jb_wake(widget);
}
