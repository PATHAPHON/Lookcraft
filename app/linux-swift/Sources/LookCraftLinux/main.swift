import CGTK4
import Foundation

let args = CommandLine.arguments
if args.contains("--smoke-test") {
    let bridge = CoreBridge.shared
    print("LookCraft Linux smoke test OK: mode=\(bridge.state.mode), interval=\(bridge.config.interval_minutes)m")
    exit(0)
}

let gtkApp = gtk_application_new("com.lookcraft.app", G_APPLICATION_DEFAULT_FLAGS)!
let gApp = UnsafeMutablePointer<GApplication>(OpaquePointer(gtkApp))

connectObjectSignal(gApp, signal: "activate") {
    GlassTheme.installCSS()
    let bridge = CoreBridge.shared
    bridge.onStateChanged = {
        TrayPopoverController.shared.refresh()
        if bridge.state.nudge_active {
            PreBreakNudgeWindowController.shared.refresh()
        }
    }
    g_application_hold(gApp)
    TrayPopoverController.shared.setup(app: gtkApp, bridge: bridge)
    bridge.startLoop()

    if args.contains("--settings") {
        SettingsWindowController.shared.show(bridge: bridge)
    } else if !bridge.config.start_hidden {
        TrayPopoverController.shared.showPopover()
    }
}

let status = g_application_run(gApp, CommandLine.argc, CommandLine.unsafeArgv)
exit(status)
