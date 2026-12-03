// RemoteControl's websocket on Linux (Linux/App/RemoteSocket.swift):
// libsoup's, as Foundation's websocket fails on Swift 6.2's Linux ("not
// supported by libcurl"). libsoup is GNOME's own HTTP library; the AppImage
// ships it already and GNOME's Flatpak runtime has it. Everything on GLib's
// main loop, so every callback comes on the main thread, where Swift's main
// actor runs.

#include "glue.h"
#include <libsoup/soup.h>

struct JbSocket {
    int refs;
    gboolean closed;
    SoupSession *session;
    SoupWebsocketConnection *connection;
    GCancellable *cancel;
    JbSocketReceived received;
    gpointer data;
};

static JbSocket *socket_ref(JbSocket *socket) { socket->refs++; return socket; }

static void socket_unref(JbSocket *socket) {
    if (--socket->refs > 0) return;
    if (socket->connection) g_signal_handlers_disconnect_by_data(socket->connection, socket);
    g_clear_object(&socket->connection);
    g_clear_object(&socket->session);
    g_object_unref(socket->cancel);
    g_free(socket);
}

// Once: Swift hears NULL, and nothing after.
static void socket_end(JbSocket *socket) {
    if (socket->closed) return;
    socket->closed = TRUE;
    g_cancellable_cancel(socket->cancel);
    socket->received(NULL, socket->data);
}

static void socket_message(SoupWebsocketConnection *connection, gint type, GBytes *message, gpointer user) {
    JbSocket *socket = user;
    if (socket->closed || type != SOUP_WEBSOCKET_DATA_TEXT) return;
    gsize length = 0;
    const char *bytes = g_bytes_get_data(message, &length);
    char *text = g_strndup(bytes, length);
    socket->received(text, socket->data);
    g_free(text);
}

static void socket_closed(SoupWebsocketConnection *connection, gpointer user) {
    socket_end(user);
}

// A property of a newer libsoup than the build's (Ubuntu 24.04's 3.4, which
// the AppImage carries too), set by name where the libsoup running has it:
// one binary runs under both.
static gboolean socket_set_if_known(SoupWebsocketConnection *connection, const char *name, const GValue *value) {
    if (!g_object_class_find_property(G_OBJECT_GET_CLASS(connection), name)) return FALSE;
    g_object_set_property(G_OBJECT(connection), name, value);
    return TRUE;
}

static void socket_connected(GObject *source, GAsyncResult *result, gpointer user) {
    JbSocket *socket = user;
    SoupWebsocketConnection *connection =
        soup_session_websocket_connect_finish(SOUP_SESSION(source), result, NULL);
    if (!connection || socket->closed) {
        if (connection) {
            soup_websocket_connection_close(connection, SOUP_WEBSOCKET_CLOSE_GOING_AWAY, NULL);
            g_object_unref(connection);
        }
        socket_end(socket);
    } else {
        socket->connection = connection;
        // A message as large as Jellyfin sends: libsoup's limit is 128 KiB,
        // and LibraryChanged lists every item a scan added, so a large scan
        // closed the socket again at each message. 4 MiB, whole or in parts.
        GValue size = G_VALUE_INIT;
        g_value_init(&size, G_TYPE_UINT64);
        g_value_set_uint64(&size, 4 << 20);
        soup_websocket_connection_set_max_incoming_payload_size(connection, 4 << 20);
        socket_set_if_known(connection, "max-total-message-size", &size);
        g_value_unset(&size);
        // A socket gone quiet (asleep at home, awake on another network)
        // still takes every send, the server's keep-alive too: only a ping
        // left unanswered shows it, closed 30 s and 15 s on. libsoup 3.6 and
        // later (the Flatpak's runtime, newer distributions).
        // ponytail: the AppImage's libsoup 3.4 has no pong check, and there
        // such a socket waits for TCP to give up (some 15 minutes); a read
        // deadline in RemoteControl would cover every libsoup.
        GValue pong = G_VALUE_INIT;
        g_value_init(&pong, G_TYPE_UINT);
        g_value_set_uint(&pong, 15);
        if (socket_set_if_known(connection, "keepalive-pong-timeout", &pong))
            soup_websocket_connection_set_keepalive_interval(connection, 30);
        g_value_unset(&pong);
        g_signal_connect(connection, "message", G_CALLBACK(socket_message), socket);
        g_signal_connect(connection, "closed", G_CALLBACK(socket_closed), socket);
    }
    socket_unref(socket);
}

static void socket_fail_soon(gpointer user) {
    socket_end(user);
    socket_unref(user);
}

JbSocket *jb_socket_connect(const char *url, JbSocketReceived received, gpointer data) {
    JbSocket *socket = g_new0(JbSocket, 1);
    socket->refs = 1;
    socket->cancel = g_cancellable_new();
    socket->received = received;
    socket->data = data;
    socket->session = soup_session_new();
    SoupMessage *message = soup_message_new("GET", url);
    if (!message) {
        // Not an address libsoup takes: closed at once, on the main loop.
        g_idle_add_once(socket_fail_soon, socket_ref(socket));
        return socket;
    }
    soup_session_websocket_connect_async(socket->session, message, NULL, NULL, G_PRIORITY_DEFAULT,
                                         socket->cancel, socket_connected, socket_ref(socket));
    g_object_unref(message);
    return socket;
}

void jb_socket_send(JbSocket *socket, const char *text) {
    if (socket->closed || !socket->connection) return;
    if (soup_websocket_connection_get_state(socket->connection) != SOUP_WEBSOCKET_STATE_OPEN) return;
    soup_websocket_connection_send_text(socket->connection, text);
}

void jb_socket_close(JbSocket *socket) {
    socket->closed = TRUE;
    g_cancellable_cancel(socket->cancel);
    if (socket->connection) {
        g_signal_handlers_disconnect_by_data(socket->connection, socket);
        if (soup_websocket_connection_get_state(socket->connection) == SOUP_WEBSOCKET_STATE_OPEN)
            soup_websocket_connection_close(socket->connection, SOUP_WEBSOCKET_CLOSE_GOING_AWAY, NULL);
    }
    socket_unref(socket);
}
