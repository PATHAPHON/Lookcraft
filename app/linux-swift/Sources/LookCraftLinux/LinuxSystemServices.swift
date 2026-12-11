import CGTK4
import CX11
import Foundation

enum LinuxSystemServices {
    private static let meetingKeywords = [
        "zoom", "teams", "webex", "discord", "skype", "slack", "obs", "meet"
    ]

    static func idleSeconds() -> UInt64 {
        if !LinuxWindowPlacement.isWayland {
            return lc_x11_idle_seconds()
        }
        // Wayland fallback via GNOME Mutter IdleMonitor DBus (returns ms)
        if let out = runQuickCommand(
            "/usr/bin/gdbus",
            args: [
                "call", "--session",
                "--dest", "org.gnome.Mutter.IdleMonitor",
                "--object-path", "/org/gnome/Mutter/IdleMonitor/Core",
                "--method", "org.gnome.Mutter.IdleMonitor.GetIdletime"
            ]
        ) {
            let digits = out.filter(\.isNumber)
            if let ms = UInt64(digits) {
                return ms / 1000
            }
        }
        return 0
    }

    static func activeMeetingApp() -> String? {
        // Check active PulseAudio/PipeWire recording stream first
        if let pactl = runQuickCommand("/usr/bin/pactl", args: ["list", "short", "source-outputs"]),
           !pactl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        {
            if let apps = runQuickCommand("/usr/bin/ps", args: ["-eo", "comm="]) {
                for line in apps.split(separator: "\n") {
                    let name = line.trimmingCharacters(in: .whitespaces).lowercased()
                    if let hit = meetingKeywords.first(where: { name.contains($0) }) {
                        return hit.capitalized
                    }
                }
            }
            return "Active Call"
        }
        return nil
    }

    static func playSound(named name: String) {
        guard name != "None", !name.isEmpty else { return }
        let freedesktopId: String
        switch name {
        case "Glass", "Ping": freedesktopId = "bell"
        case "Tink", "Pop": freedesktopId = "message-new-instant"
        case "Hero", "Purr": freedesktopId = "complete"
        default: freedesktopId = "dialog-information"
        }
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runQuickCommand("/usr/bin/canberra-gtk-play", args: ["-i", freedesktopId])
        }
    }

    static func lockScreen() {
        DispatchQueue.global(qos: .userInitiated).async {
            if runQuickCommand("/usr/bin/loginctl", args: ["lock-session"]) == nil {
                _ = runQuickCommand("/usr/bin/xdg-screensaver", args: ["lock"])
            }
        }
    }

    static func setAutostart(enabled: Bool) {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dir = home.appendingPathComponent(".config/autostart")
        let file = dir.appendingPathComponent("lookcraft.desktop")
        if !enabled {
            try? FileManager.default.removeItem(at: file)
            return
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let execPath = ProcessInfo.processInfo.arguments.first ?? "lookcraft"
        let desktop = """
        [Desktop Entry]
        Type=Application
        Name=LookCraft
        Comment=Smart eye-break & wellness companion
        Exec=\(execPath)
        Terminal=false
        Categories=Utility;
        X-GNOME-Autostart-enabled=true
        """
        try? desktop.write(to: file, atomically: true, encoding: .utf8)
    }

    static func captureDesktopOrWallpaperPath() -> String? {
        let tmpPath = "/tmp/lookcraft-backdrop-\(getpid()).png"
        // 1. wlroots (Hyprland / Sway) grim
        if LinuxWindowPlacement.isWayland,
           FileManager.default.isExecutableFile(atPath: "/usr/bin/grim"),
           runQuickCommand("/usr/bin/grim", args: [tmpPath]) != nil,
           FileManager.default.fileExists(atPath: tmpPath)
        {
            return tmpPath
        }
        // 2. X11 import / scrot
        if !LinuxWindowPlacement.isWayland,
           FileManager.default.isExecutableFile(atPath: "/usr/bin/scrot"),
           runQuickCommand("/usr/bin/scrot", args: ["-o", tmpPath]) != nil,
           FileManager.default.fileExists(atPath: tmpPath)
        {
            return tmpPath
        }
        // 3. GNOME wallpaper URI fallback
        if let raw = runQuickCommand(
            "/usr/bin/gsettings",
            args: ["get", "org.gnome.desktop.background", "picture-uri-dark"]
        ) ?? runQuickCommand(
            "/usr/bin/gsettings",
            args: ["get", "org.gnome.desktop.background", "picture-uri"]
        ) {
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            if cleaned.hasPrefix("file://"),
               let url = URL(string: cleaned),
               FileManager.default.fileExists(atPath: url.path)
            {
                return url.path
            }
        }
        return nil
    }

    static func sfSymbolToGtkIcon(_ symbol: String) -> String {
        switch symbol {
        case "drop.fill": return "weather-showers-symbolic"
        case "figure.stand", "figure.walk": return "accessibility-symbolic"
        case "lungs.fill": return "weather-windy-symbolic"
        case "cup.and.saucer.fill": return "emoji-food-symbolic"
        case "eye", "eye.slash": return "view-reveal-symbolic"
        case "heart.fill", "bolt.heart.fill": return "emblem-favorite-symbolic"
        case "leaf.fill": return "weather-clear-symbolic"
        case "sun.max.fill": return "weather-clear-symbolic"
        case "hand.raised.fill": return "action-unavailable-symbolic"
        case "sparkles": return "starred-symbolic"
        case "clock": return "preferences-system-time-symbolic"
        case "gearshape.fill": return "emblem-system-symbolic"
        case "bell.fill": return "preferences-system-notifications-symbolic"
        case "speaker.wave.2.fill": return "audio-speakers-symbolic"
        default: return "emblem-favorite-symbolic"
        }
    }

    private static func runQuickCommand(_ path: String, args: [String]) -> String? {
        guard FileManager.default.isExecutableFile(atPath: path) else { return nil }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = args
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        do {
            try proc.run()
            proc.waitUntilExit()
            guard proc.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }
}
