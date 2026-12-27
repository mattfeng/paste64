import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

struct TargetApp: Codable, Identifiable, Equatable {
    let id: String
    let name: String

    static let defaults = [
        TargetApp(id: "com.mitchellh.ghostty", name: "Ghostty"),
        TargetApp(id: "com.apple.Terminal", name: "Terminal")
    ]

    var icon: NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage(size: NSSize(width: 30, height: 30))
    }
}

final class Settings: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var enabled: Bool { didSet { defaults.set(enabled, forKey: "enabled") } }
    @Published var apps: [TargetApp] { didSet {
        if let data = try? JSONEncoder().encode(apps) { defaults.set(data, forKey: "apps") }
    } }
    @Published var format: PasteFormat { didSet { defaults.set(format.rawValue, forKey: "format") } }
    @Published var restoreDelay: Double { didSet { defaults.set(restoreDelay, forKey: "restoreDelay") } }
    @Published var status = "Starting…"
    @Published var detail = ""
    @Published var ready = false

    init() {
        let defaults = UserDefaults.standard
        enabled = defaults.object(forKey: "enabled") as? Bool ?? true
        if let data = defaults.data(forKey: "apps"),
           let saved = try? JSONDecoder().decode([TargetApp].self, from: data) {
            apps = saved
        } else {
            apps = TargetApp.defaults
        }
        format = PasteFormat(rawValue: defaults.string(forKey: "format") ?? "") ?? .raw
        let delay = defaults.double(forKey: "restoreDelay")
        restoreDelay = [0.5, 1.0, 2.0].contains(delay) ? delay : 1.0
    }

    func includes(_ bundleID: String?) -> Bool {
        guard let bundleID else { return false }
        return apps.contains { $0.id == bundleID }
    }

    /// Let the user choose installed application bundles. Persist bundle IDs rather
    /// than file paths so app updates and relocations do not break matching.
    func chooseApps() {
        let panel = NSOpenPanel()
        panel.title = "Choose applications"
        panel.prompt = "Add"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier,
                  id != Bundle.main.bundleIdentifier, !includes(id) else { continue }
            let name = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
                ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
                ?? url.deletingPathExtension().lastPathComponent
            apps.append(TargetApp(id: id, name: name))
        }
    }
}
