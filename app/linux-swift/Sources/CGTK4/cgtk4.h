#ifndef CGTK4_SHIM_H
#define CGTK4_SHIM_H

#include <gtk/gtk.h>
#include <cairo/cairo.h>
#include <gio/gio.h>

static inline gulong lc_signal_connect(
    gpointer instance,
    const gchar *detailed_signal,
    GCallback c_handler,
    gpointer data
) {
    return g_signal_connect_data(instance, detailed_signal, c_handler, data, NULL, 0);
}

static inline gulong lc_signal_connect_swapped(
    gpointer instance,
    const gchar *detailed_signal,
    GCallback c_handler,
    gpointer data
) {
    return g_signal_connect_data(instance, detailed_signal, c_handler, data, NULL, G_CONNECT_SWAPPED);
}

static inline void lc_css_provider_load_from_string(GtkCssProvider *provider, const char *css) {
#if GTK_CHECK_VERSION(4, 12, 0)
    gtk_css_provider_load_from_string(provider, css);
#else
    gtk_css_provider_load_from_data(provider, css, -1);
#endif
}

static inline void lc_window_set_empty_input_region(GtkWindow *window) {
    GtkNative *native = GTK_NATIVE(window);
    GdkSurface *surface = gtk_native_get_surface(native);
    if (!surface) return;
    cairo_region_t *empty = cairo_region_create();
    gdk_surface_set_input_region(surface, empty);
    cairo_region_destroy(empty);
}

#endif
