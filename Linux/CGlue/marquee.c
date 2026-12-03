// A line of the player bar's song too long for its column (PlayerBar.swift):
// it fades out over the column's last 16 points; under the pointer it
// slides left at a calm pace until its end shows, rests a second there and
// slides back, again and again while the pointer stays. A line that fits
// never moves, and nothing moves where the desktop asks for no animations.
// The Mac's bar does the same (Jukebox/NowPlaying/PlayerBar.swift, Marquee).
//
// A follower is the same line's links, laid over it in the song's overlay
// (so the song's button stays the click target): it moves and fades with
// its leader, so the links stay on their words.
#include "glue.h"
#include <math.h>

#define FADE 16.0          // points of fade at a cut edge
#define PACE 30.0          // points a second, going
#define BACK_PACE 90.0     // points a second, coming back
#define REST 1.0           // seconds at each end
#define FIRST_REST 0.5     // seconds before the first slide

struct _JbMarquee {
    GtkWidget parent;
    GtkWidget *child;
    struct _JbMarquee *leader, *follower;
    double offset, from;
    int overflow;
    // The pointer over the song; hovered: and this line is moving for it.
    gboolean pointer, hovered;
    gint64 since;
    guint tick;
};

G_DECLARE_FINAL_TYPE(JbMarquee, jb_marquee, JB, MARQUEE, GtkWidget)
G_DEFINE_FINAL_TYPE(JbMarquee, jb_marquee, GTK_TYPE_WIDGET)

static int natural_width(GtkWidget *child) {
    int least = 0, natural = 0;
    gtk_widget_measure(child, GTK_ORIENTATION_HORIZONTAL, -1, &least, &natural, NULL, NULL);
    return MAX(least, natural);
}

// As wide as its words, down to nothing: the column says how much shows.
static void jb_marquee_measure(GtkWidget *widget, GtkOrientation orientation, int for_size,
                               int *minimum, int *natural, int *minimum_baseline, int *natural_baseline) {
    JbMarquee *self = JB_MARQUEE(widget);
    *minimum = *natural = 0;
    if (!self->child || !gtk_widget_get_visible(self->child)) return;
    if (orientation == GTK_ORIENTATION_HORIZONTAL) {
        *minimum = 0;
        *natural = natural_width(self->child);
    } else {
        gtk_widget_measure(self->child, orientation, -1, minimum, natural, minimum_baseline, natural_baseline);
    }
}

static void jb_marquee_restart(JbMarquee *self);

// The words at their whole width, moved left by the offset (the leader's,
// for a follower), so a click finds them where they are drawn.
static void jb_marquee_allocate(GtkWidget *widget, int width, int height, int baseline) {
    JbMarquee *self = JB_MARQUEE(widget);
    if (!self->child) return;
    int whole = natural_width(self->child);
    if (!self->leader) {
        self->overflow = MAX(0, whole - width);
        self->offset = MIN(self->offset, self->overflow);
        // A new song too long for the column, under a pointer that stayed.
        if (self->pointer && !self->hovered && self->overflow > 0) jb_marquee_restart(self);
    }
    double offset = self->leader ? self->leader->offset : self->offset;
    GskTransform *moved = gsk_transform_translate(NULL, &GRAPHENE_POINT_INIT(-(float)offset, 0));
    gtk_widget_allocate(self->child, whole, height, baseline, moved);
}

// The fade at an edge that cuts words: on the right while the end is
// hidden, on the left once it has moved, each as wide as what is hidden
// there, up to FADE, so it comes and goes with the words.
static void jb_marquee_snapshot(GtkWidget *widget, GtkSnapshot *snapshot) {
    JbMarquee *self = JB_MARQUEE(widget);
    if (!self->child) return;
    JbMarquee *source = self->leader ? self->leader : self;
    double width = gtk_widget_get_width(widget), height = gtk_widget_get_height(widget);
    double left = MIN(source->offset, FADE), right = MIN(MAX(source->overflow - source->offset, 0), FADE);
    graphene_rect_t box = GRAPHENE_RECT_INIT(0, 0, width, height);
    gtk_snapshot_push_clip(snapshot, &box);
    if (width > 0 && (left > 0 || right > 0)) {
        double a = MIN(left / width, 0.5), b = MAX(1 - right / width, 0.5);
        GskColorStop stops[4] = {
            {0, {0, 0, 0, left > 0 ? 0 : 1}}, {a, {0, 0, 0, 1}},
            {b, {0, 0, 0, 1}}, {1, {0, 0, 0, right > 0 ? 0 : 1}},
        };
        gtk_snapshot_push_mask(snapshot, GSK_MASK_MODE_ALPHA);
        gtk_snapshot_append_linear_gradient(snapshot, &box, &GRAPHENE_POINT_INIT(0, 0),
                                            &GRAPHENE_POINT_INIT((float)width, 0), stops, 4);
        gtk_snapshot_pop(snapshot);
        gtk_widget_snapshot_child(widget, self->child, snapshot);
        gtk_snapshot_pop(snapshot);
    } else {
        gtk_widget_snapshot_child(widget, self->child, snapshot);
    }
    gtk_snapshot_pop(snapshot);
}

// Only its words are a target: a click beside them goes to what is under
// it (the song's button, past a follower).
static gboolean jb_marquee_contains(GtkWidget *widget, double x, double y) { return FALSE; }

static void jb_marquee_moved(JbMarquee *self) {
    gtk_widget_queue_allocate(GTK_WIDGET(self));
    gtk_widget_queue_draw(GTK_WIDGET(self));
    if (self->follower) {
        gtk_widget_queue_allocate(GTK_WIDGET(self->follower));
        gtk_widget_queue_draw(GTK_WIDGET(self->follower));
    }
}

static double ease(double t) { return 0.5 - 0.5 * cos(G_PI * CLAMP(t, 0, 1)); }

static gboolean jb_marquee_tick(GtkWidget *widget, GdkFrameClock *clock, gpointer data) {
    JbMarquee *self = JB_MARQUEE(widget);
    double t = (gdk_frame_clock_get_frame_time(clock) - self->since) / 1e6;
    if (!self->hovered) {
        // The pointer gone: back to the start in 0.3 s.
        self->offset = self->from * (1 - ease(t / 0.3));
        if (t >= 0.3) {
            self->offset = 0;
            self->tick = 0;
            jb_marquee_moved(self);
            return G_SOURCE_REMOVE;
        }
    } else {
        double over = self->overflow, ahead = over / PACE, back = MAX(0.4, over / BACK_PACE);
        double p = fmod(t + REST - FIRST_REST, REST + ahead + REST + back);
        if (p < REST) self->offset = 0;
        else if ((p -= REST) < ahead) self->offset = over * p / ahead;
        else if ((p -= ahead) < REST) self->offset = over;
        else self->offset = over * (1 - ease((p - REST) / back));
    }
    jb_marquee_moved(self);
    return G_SOURCE_CONTINUE;
}

static void jb_marquee_dispose(GObject *object) {
    JbMarquee *self = JB_MARQUEE(object);
    g_clear_pointer(&self->child, gtk_widget_unparent);
    G_OBJECT_CLASS(jb_marquee_parent_class)->dispose(object);
}

static void jb_marquee_class_init(JbMarqueeClass *klass) {
    G_OBJECT_CLASS(klass)->dispose = jb_marquee_dispose;
    GTK_WIDGET_CLASS(klass)->measure = jb_marquee_measure;
    GTK_WIDGET_CLASS(klass)->size_allocate = jb_marquee_allocate;
    GTK_WIDGET_CLASS(klass)->snapshot = jb_marquee_snapshot;
    GTK_WIDGET_CLASS(klass)->contains = jb_marquee_contains;
    gtk_widget_class_set_css_name(GTK_WIDGET_CLASS(klass), "marquee");
}

static void jb_marquee_init(JbMarquee *self) {
    gtk_widget_set_overflow(GTK_WIDGET(self), GTK_OVERFLOW_HIDDEN);
}

GtkWidget *jb_marquee_new(GtkWidget *child, GtkWidget *leader) {
    JbMarquee *self = g_object_new(jb_marquee_get_type(), NULL);
    self->child = child;
    gtk_widget_set_parent(child, GTK_WIDGET(self));
    // One follower a leader, as the bar has; both live as long as the
    // bar, so no weak references.
    if (leader) {
        self->leader = JB_MARQUEE(leader);
        self->leader->follower = self;
    }
    return GTK_WIDGET(self);
}

static void jb_marquee_restart(JbMarquee *self) {
    GtkWidget *widget = GTK_WIDGET(self);
    self->hovered = self->pointer && self->overflow > 0 && adw_get_enable_animations(widget);
    self->from = self->offset;
    self->since = g_get_monotonic_time();
    gboolean moves = self->hovered || self->offset > 0;
    if (moves && !self->tick) self->tick = gtk_widget_add_tick_callback(widget, jb_marquee_tick, NULL, NULL);
    if (!moves && self->tick) {
        gtk_widget_remove_tick_callback(widget, self->tick);
        self->tick = 0;
    }
}

void jb_marquee_hover(GtkWidget *widget, gboolean on) {
    JbMarquee *self = JB_MARQUEE(widget);
    if (self->leader) return;
    self->pointer = on;
    jb_marquee_restart(self);
}
