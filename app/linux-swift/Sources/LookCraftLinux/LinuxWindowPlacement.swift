import CGTK4
import CGtkLayerShell
import Foundation

enum LayerRole {
    case topHUD
    case fullscreenOverlay
    case clickThroughFullscreen
}

enum LinuxWindowPlacement {
    static var isWayland: Bool {
        ProcessInfo.processInfo.environment["WAYLAND_DISPLAY"] != nil
    }

    static var isLayerShellSupported: Bool {
        gtk_layer_is_supported() != 0
    }

    static func configure(
        _ window: UnsafeMutablePointer<GtkWindow>,
        role: LayerRole,
        exclusiveKeyboard: Bool = false
    ) {
        gtk_window_set_decorated(window, 0)

        if isLayerShellSupported {
            gtk_layer_init_for_window(window)
            gtk_layer_set_namespace(window, "lookcraft")

            switch role {
            case .topHUD:
                gtk_layer_set_layer(window, GTK_LAYER_SHELL_LAYER_OVERLAY)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_TOP, 1)
                gtk_layer_set_margin(window, GTK_LAYER_SHELL_EDGE_TOP, 18)
                gtk_layer_set_keyboard_mode(window, GTK_LAYER_SHELL_KEYBOARD_MODE_NONE)

            case .fullscreenOverlay:
                gtk_layer_set_layer(window, GTK_LAYER_SHELL_LAYER_OVERLAY)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_TOP, 1)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_BOTTOM, 1)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_LEFT, 1)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_RIGHT, 1)
                gtk_layer_set_exclusive_zone(window, -1)
                gtk_layer_set_keyboard_mode(
                    window,
                    exclusiveKeyboard
                        ? GTK_LAYER_SHELL_KEYBOARD_MODE_EXCLUSIVE
                        : GTK_LAYER_SHELL_KEYBOARD_MODE_ON_DEMAND
                )

            case .clickThroughFullscreen:
                gtk_layer_set_layer(window, GTK_LAYER_SHELL_LAYER_OVERLAY)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_TOP, 1)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_BOTTOM, 1)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_LEFT, 1)
                gtk_layer_set_anchor(window, GTK_LAYER_SHELL_EDGE_RIGHT, 1)
                gtk_layer_set_exclusive_zone(window, -1)
                gtk_layer_set_keyboard_mode(window, GTK_LAYER_SHELL_KEYBOARD_MODE_NONE)
            }
        } else {
            // GNOME Wayland / X11 fallback
            switch role {
            case .topHUD:
                gtk_window_set_resizable(window, 0)
            case .fullscreenOverlay, .clickThroughFullscreen:
                gtk_window_fullscreen(window)
            }
        }
    }

    static func makeClickThroughAfterRealize(_ window: UnsafeMutablePointer<GtkWindow>) {
        let widget = UnsafeMutablePointer<GtkWidget>(OpaquePointer(window))
        connectSignal(widget, signal: "realize") {
            lc_window_set_empty_input_region(window)
        }
    }
}
