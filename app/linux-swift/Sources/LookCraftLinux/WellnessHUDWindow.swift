import CGTK4
import Foundation

struct WellnessReminderItem: Equatable {
    let id = UUID()
    let reminderId: String
    let title: String
    let icon: String
    let size: ReminderSize
    let sound: String
    let stayUntilDismissed: Bool
}

final class WellnessHUDWindowController {
    static let shared = WellnessHUDWindowController()

    private var activeItems: [WellnessReminderItem] = []
    private var foldedItems: [WellnessReminderItem] = []
    private var queuedBatches: [[WellnessReminderItem]] = []
    private var isHiddenForBreak = false
    private var soundsEnabled = true

    private var window: UnsafeMutablePointer<GtkWindow>?
    private var autoDismissTimerId: guint = 0

    private init() {}

    func enqueue(_ items: [WellnessReminderItem], config: CoreConfig) {
        guard !items.isEmpty else { return }
        soundsEnabled = config.sounds_enabled

        let waitingInteractive = activeItems.filter { $0.stayUntilDismissed }
        for item in waitingInteractive {
            if !foldedItems.contains(where: { $0.reminderId == item.reminderId }) {
                foldedItems.append(item)
            }
        }

        cancelAutoDismiss()

        if config.combine_due_reminders {
            activeItems = items
            playFirstSound(in: items)
        } else {
            activeItems = [items[0]]
            if items.count > 1 {
                queuedBatches.append(contentsOf: items.dropFirst().map { [$0] })
            }
            playFirstSound(in: [items[0]])
        }

        if !isHiddenForBreak {
            rebuildWindow()
            if config.ripple_on_reminder {
                ScreenRippleWindowController.shared.trigger()
            }
        }
        scheduleAutoDismissIfNeeded()
    }

    func hideForBreak() {
        isHiddenForBreak = true
        cancelAutoDismiss()
        destroyWindow()
    }

    func restoreAfterBreak() {
        isHiddenForBreak = false
        if !activeItems.isEmpty || !foldedItems.isEmpty {
            rebuildWindow()
            scheduleAutoDismissIfNeeded()
        }
    }

    private func dismissItem(_ item: WellnessReminderItem) {
        activeItems.removeAll { $0.id == item.id }
        if activeItems.isEmpty {
            cancelAutoDismiss()
            advanceQueueOrCollapse()
        } else {
            rebuildWindow()
            scheduleAutoDismissIfNeeded()
        }
    }

    private func expandFoldedOrb() {
        guard !foldedItems.isEmpty else { return }
        cancelAutoDismiss()
        activeItems.append(contentsOf: foldedItems)
        foldedItems.removeAll()
        rebuildWindow()
        scheduleAutoDismissIfNeeded()
    }

    private func advanceQueueOrCollapse() {
        if !queuedBatches.isEmpty {
            let next = queuedBatches.removeFirst()
            activeItems = next
            playFirstSound(in: next)
            rebuildWindow()
            scheduleAutoDismissIfNeeded()
        } else if !foldedItems.isEmpty {
            rebuildWindow()
        } else {
            destroyWindow()
        }
    }

    private func scheduleAutoDismissIfNeeded() {
        cancelAutoDismiss()
        guard !activeItems.isEmpty else { return }
        guard !activeItems.contains(where: { $0.stayUntilDismissed }) else { return }

        autoDismissTimerId = scheduleRepeatingTimer(intervalMs: 6000) { [weak self] in
            guard let self else { return false }
            self.autoDismissTimerId = 0
            self.activeItems.removeAll()
            self.advanceQueueOrCollapse()
            return false
        }
    }

    private func cancelAutoDismiss() {
        if autoDismissTimerId != 0 {
            g_source_remove(autoDismissTimerId)
            autoDismissTimerId = 0
        }
    }

    private func playFirstSound(in items: [WellnessReminderItem]) {
        guard soundsEnabled else { return }
        if let s = items.map(\.sound).first(where: { !$0.isEmpty && $0 != "None" }) {
            LinuxSystemServices.playSound(named: s)
        }
    }

    private func rebuildWindow() {
        destroyWindow()
        guard !activeItems.isEmpty || !foldedItems.isEmpty else { return }

        let winPtr = gtk_window_new()!
        let win = UnsafeMutablePointer<GtkWindow>(OpaquePointer(winPtr))
        gtk_widget_add_css_class(winPtr, "transparent-window")
        LinuxWindowPlacement.configure(win, role: .topHUD)

        let root = gtk_box_new(GTK_ORIENTATION_VERTICAL, 8)!
        gtk_widget_set_halign(root, GTK_ALIGN_CENTER)

        if !foldedItems.isEmpty {
            let orbBtn = gtk_button_new()!
            gtk_widget_add_css_class(orbBtn, "glass-orb")
            let orbBox = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 6)!
            gtk_widget_set_margin_start(orbBox, 10)
            gtk_widget_set_margin_end(orbBox, 10)
            gtk_widget_set_margin_top(orbBox, 6)
            gtk_widget_set_margin_bottom(orbBox, 6)

            let iconName = LinuxSystemServices.sfSymbolToGtkIcon(foldedItems.first?.icon ?? "bell.fill")
            let img = gtk_image_new_from_icon_name(iconName)!
            let countLbl = gtk_label_new("\(foldedItems.count)")!
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(orbBox)), img)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(orbBox)), countLbl)
            gtk_button_set_child(UnsafeMutablePointer(OpaquePointer(orbBtn)), orbBox)

            connectSignal(orbBtn, signal: "clicked") { [weak self] in
                self?.expandFoldedOrb()
            }
            gtk_widget_set_halign(orbBtn, GTK_ALIGN_CENTER)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(root)), orbBtn)
        }

        for item in activeItems {
            let pill = buildPillRow(item)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(root)), pill)
        }

        gtk_window_set_child(win, root)
        gtk_window_present(win)
        window = win
    }

    private func buildPillRow(_ item: WellnessReminderItem) -> UnsafeMutablePointer<GtkWidget> {
        let width: Int32 = switch item.size {
        case .small: 300
        case .medium: 360
        case .large: 430
        }
        let vPad: Int32 = switch item.size {
        case .small: 8
        case .medium: 11
        case .large: 14
        }

        let row = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 12)!
        gtk_widget_add_css_class(row, "glass-pill")
        gtk_widget_set_size_request(row, width, -1)
        gtk_widget_set_margin_start(row, 14)
        gtk_widget_set_margin_end(row, 14)
        gtk_widget_set_margin_top(row, vPad)
        gtk_widget_set_margin_bottom(row, vPad)

        let iconName = LinuxSystemServices.sfSymbolToGtkIcon(item.icon)
        let img = gtk_image_new_from_icon_name(iconName)!
        gtk_image_set_pixel_size(OpaquePointer(img), item.size == .large ? 22 : 18)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), img)

        let textCol = gtk_box_new(GTK_ORIENTATION_VERTICAL, 2)!
        gtk_widget_set_hexpand(textCol, 1)
        let titleLbl = gtk_label_new(item.title)!
        gtk_widget_set_halign(titleLbl, GTK_ALIGN_START)
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(textCol)), titleLbl)

        if item.stayUntilDismissed {
            let sub = gtk_label_new("Tap checkmark when done")!
            gtk_widget_add_css_class(sub, "dim-label")
            gtk_widget_set_halign(sub, GTK_ALIGN_START)
            gtk_box_append(UnsafeMutablePointer(OpaquePointer(textCol)), sub)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), textCol)

        let dismissBtn = gtk_button_new_from_icon_name(
            item.stayUntilDismissed ? "emblem-ok-symbolic" : "window-close-symbolic"
        )!
        gtk_widget_add_css_class(dismissBtn, "glass-btn-secondary")
        connectSignal(dismissBtn, signal: "clicked") { [weak self] in
            self?.dismissItem(item)
        }
        gtk_box_append(UnsafeMutablePointer(OpaquePointer(row)), dismissBtn)
        return row
    }

    private func destroyWindow() {
        if let win = window {
            window = nil
            gtk_window_destroy(win)
        }
    }
}
