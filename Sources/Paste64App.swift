import AppKit
import Combine
import SwiftUI

@main
struct Paste64App {
    @MainActor
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { application.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = Settings()
    private lazy var engine = PasteEngine(settings: settings)
    private var statusItem: NSStatusItem?
    private var menu: NSMenu?
    private var preferences: NSWindow?
    private var observers: Set<AnyCancellable> = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Paste64")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "Paste64"
            button.setAccessibilityLabel("Paste64")
        }
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.statusItem = item
        self.menu = menu
        rebuildMenu()
        settings.$status.sink { [weak self] status in
            self?.statusItem?.button?.toolTip = "Paste64 — " + status
        }.store(in: &observers)
        engine.start()
        if !UserDefaults.standard.bool(forKey: "hasOpenedSettings") || (settings.enabled && !settings.ready) {
            openSettings()
        }
    }

    func menuWillOpen(_ menu: NSMenu) { rebuildMenu() }

    private func rebuildMenu() {
        guard let menu else { return }
        menu.removeAllItems()
        let status = NSMenuItem(title: "Paste64 · " + settings.status, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        let toggle = NSMenuItem(
            title: settings.enabled ? "Pause conversion" : "Resume conversion",
            action: #selector(toggleConversion), keyEquivalent: ""
        )
        toggle.target = self
        menu.addItem(toggle)
        let preferences = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        preferences.target = self
        menu.addItem(preferences)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Paste64", action: #selector(quitApplication), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
    }

    @objc private func toggleConversion() { settings.enabled.toggle() }

    @objc private func openSettings() {
        UserDefaults.standard.set(true, forKey: "hasOpenedSettings")
        if preferences == nil {
            let content = NSHostingController(rootView: PreferencesView(settings: settings, engine: engine))
            let window = NSWindow(contentViewController: content)
            window.title = "Paste64 Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            preferences = window
        }
        NSApp.activate(ignoringOtherApps: true)
        preferences?.makeKeyAndOrderFront(nil)
    }

    @objc private func quitApplication() { NSApp.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
        observers.removeAll()
    }
}
