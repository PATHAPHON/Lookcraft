import CGTK4
import Foundation

final class CallbackBox {
    let handler: () -> Void
    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }
}

private let releaseBox: GDestroyNotify = { ptr in
    guard let ptr else { return }
    Unmanaged<CallbackBox>.fromOpaque(ptr).release()
}

private let invokeBox: @convention(c) (gpointer?, gpointer?) -> Void = { _, userData in
    guard let userData else { return }
    let box = Unmanaged<CallbackBox>.fromOpaque(userData).takeUnretainedValue()
    box.handler()
}

func connectSignal(
    _ instance: UnsafeMutablePointer<GtkWidget>,
    signal: String,
    handler: @escaping () -> Void
) {
    let box = CallbackBox(handler)
    let ptr = Unmanaged.passRetained(box).toOpaque()
    let key = "lc_cb_\(UUID().uuidString)"
    g_object_set_data_full(UnsafeMutablePointer(OpaquePointer(instance)), key, ptr, releaseBox)
    lc_signal_connect(
        UnsafeMutablePointer(OpaquePointer(instance)),
        signal,
        unsafeBitCast(invokeBox, to: GCallback.self),
        ptr
    )
}

func connectObjectSignal(
    _ object: gpointer,
    signal: String,
    handler: @escaping () -> Void
) {
    let box = CallbackBox(handler)
    let ptr = Unmanaged.passRetained(box).toOpaque()
    let key = "lc_cb_\(UUID().uuidString)"
    g_object_set_data_full(UnsafeMutablePointer(OpaquePointer(object)), key, ptr, releaseBox)
    lc_signal_connect(object, signal, unsafeBitCast(invokeBox, to: GCallback.self), ptr)
}

func connectObjectSignal(
    _ object: OpaquePointer,
    signal: String,
    handler: @escaping () -> Void
) {
    connectObjectSignal(UnsafeMutableRawPointer(object), signal: signal, handler: handler)
}

func scheduleRepeatingTimer(intervalMs: UInt32, handler: @escaping () -> Bool) -> guint {
    final class TimerBox {
        let handler: () -> Bool
        init(_ handler: @escaping () -> Bool) { self.handler = handler }
    }
    let box = TimerBox(handler)
    let ptr = Unmanaged.passRetained(box).toOpaque()
    let cb: GSourceFunc = { userData in
        guard let userData else { return 0 }
        let b = Unmanaged<TimerBox>.fromOpaque(userData).takeUnretainedValue()
        return b.handler() ? 1 : 0
    }
    let destroy: GDestroyNotify = { userData in
        guard let userData else { return }
        Unmanaged<TimerBox>.fromOpaque(userData).release()
    }
    return g_timeout_add_full(G_PRIORITY_DEFAULT, intervalMs, cb, ptr, destroy)
}

func setDrawFunc(
    _ area: UnsafeMutablePointer<GtkDrawingArea>,
    draw: @escaping (OpaquePointer, Int32, Int32) -> Void
) {
    final class DrawBox {
        let draw: (OpaquePointer, Int32, Int32) -> Void
        init(_ draw: @escaping (OpaquePointer, Int32, Int32) -> Void) { self.draw = draw }
    }
    let box = DrawBox(draw)
    let ptr = Unmanaged.passRetained(box).toOpaque()
    let cb: GtkDrawingAreaDrawFunc = { _, cr, width, height, userData in
        guard let cr, let userData else { return }
        let b = Unmanaged<DrawBox>.fromOpaque(userData).takeUnretainedValue()
        b.draw(cr, width, height)
    }
    let destroy: GDestroyNotify = { userData in
        guard let userData else { return }
        Unmanaged<DrawBox>.fromOpaque(userData).release()
    }
    gtk_drawing_area_set_draw_func(area, cb, ptr, destroy)
}
