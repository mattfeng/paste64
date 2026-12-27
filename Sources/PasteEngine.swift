import AppKit
import ApplicationServices
import Combine
import CoreGraphics
import Foundation

/// Reacts only to Command-V in the user's allowlisted foreground applications.
/// All pasteboard access and session state live on the main run loop.
final class PasteEngine {
    private let settings: Settings
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var observers: Set<AnyCancellable> = []
    private var activationObserver: NSObjectProtocol?
    private var permissionTimer: Timer?
    private let encodeQueue = DispatchQueue(label: "Paste64.encode", qos: .userInitiated)
    private let pasteboard = NSPasteboard.general
    private let marker: Int64 = 0x50415354453634

    private struct Request {
        let id: UUID
        let pid: pid_t
        let bundleID: String
        let count: Int
        let key: CGKeyCode
        let flags: CGEventFlags
        let format: PasteFormat
    }
    private struct Replacement {
        let pid: pid_t
        let ownerCount: Int
        let original: [[Representation]]
    }
    private var pending: Request?
    private var replacement: Replacement?
    private var restoreTimer: DispatchWorkItem?

    init(settings: Settings) { self.settings = settings }

    func start() {
        settings.$enabled.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }.store(in: &observers)
        settings.$apps.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.configurationChanged() }
        }.store(in: &observers)
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.frontmostChanged() }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
        refresh()
    }

    func stop() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        observers.removeAll()
        if let observer = activationObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        activationObserver = nil
        pending = nil
        restoreClipboard()
        uninstallTap()
    }

    func requestPermissions() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        refresh()
        if AXIsProcessTrusted(), tap == nil, !CGPreflightListenEventAccess() {
            _ = CGRequestListenEventAccess()
        }
        if !settings.ready,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func openInputMonitoring() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    private func configurationChanged() {
        if let current = pending, !settings.includes(current.bundleID) { pending = nil }
        if let active = replacement, !settings.includes(NSRunningApplication(processIdentifier: active.pid)?.bundleIdentifier) {
            restoreClipboard()
        }
    }

    private func refresh() {
        if !settings.enabled {
            pending = nil
            restoreClipboard()
            uninstallTap()
            publish(ready: false, status: "Paused")
            return
        }
        guard AXIsProcessTrusted() else {
            pending = nil
            restoreClipboard()
            uninstallTap()
            publish(ready: false, status: "Accessibility permission needed")
            return
        }
        if tap == nil { installTap() }
        if let tap {
            if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
            if CGEvent.tapIsEnabled(tap: tap) {
                publish(ready: true, status: "Active")
                return
            }
        }
        publish(ready: false, status: "Keyboard access needed")
    }

    private func publish(ready: Bool, status: String) {
        if settings.ready != ready { settings.ready = ready }
        if settings.status != status { settings.status = status }
    }

    private func installTap() {
        let mask = CGEventMask(1) << CGEventType.keyDown.rawValue
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let engine = Unmanaged<PasteEngine>.fromOpaque(context).takeUnretainedValue()
            return engine.handle(type: type, event: event)
        }
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else { return }
        self.tap = tap
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func uninstallTap() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
    }

    private func frontmostChanged() {
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if let request = pending, pid != request.pid { pending = nil }
        if let active = replacement, pid != active.pid { restoreClipboard() }
    }

    /// Return the original event for every unmatched keystroke. The only
    /// suppressed events are genuine image-paste shortcuts in approved apps.
    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let passthrough = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, settings.enabled { CGEvent.tapEnable(tap: tap, enable: true) }
            return passthrough
        }
        guard type == .keyDown, settings.enabled,
              event.getIntegerValueField(.eventSourceUserData) != marker,
              event.getIntegerValueField(.eventSourceUnixProcessID) != Int64(ProcessInfo.processInfo.processIdentifier) else { return passthrough }
        let modifierMask: CGEventFlags = [.maskCommand, .maskShift, .maskControl, .maskAlternate]
        guard event.flags.intersection(modifierMask) == .maskCommand else { return passthrough }
        let key = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
        let characters = NSEvent(cgEvent: event)?.charactersIgnoringModifiers?.lowercased()
        guard characters == "v" || (characters == nil && key == 9) else { return passthrough }

        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier else { return passthrough }
        let pid = app.processIdentifier
        let included = settings.includes(bundleID)

        if let active = replacement {
            if pasteboard.changeCount == active.ownerCount, included, active.pid == pid {
                // Rapid consecutive pastes of the same image are safe.
                scheduleRestore()
                return passthrough
            }
            restoreClipboard()
        }
        if let request = pending {
            if request.pid == pid, included,
               pasteboard.changeCount == request.count { return nil }
            pending = nil
        }
        guard included else { return passthrough }
        let count = pasteboard.changeCount
        // Type inspection only. Never read content from an unrelated app's paste.
        guard let items = pasteboard.pasteboardItems,
              items.contains(where: { item in item.types.contains { ClipboardCodec.isImage($0.rawValue) } })
        else { return passthrough }

        let request = Request(id: UUID(), pid: pid, bundleID: bundleID, count: count,
                              key: key, flags: event.flags, format: settings.format)
        pending = request
        // Leave the event callback immediately; materialization and encoding
        // can be expensive, especially for large screenshots.
        DispatchQueue.main.async { [weak self] in self?.prepare(request) }
        return nil
    }

    private func valid(_ request: Request) -> Bool {
        pending?.id == request.id && settings.enabled && settings.includes(request.bundleID)
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == request.pid
            && pasteboard.changeCount == request.count
    }

    private func prepare(_ request: Request) {
        guard valid(request) else { abandon(request); return }
        do {
            let snapshot = try captureClipboard()
            guard valid(request) else { abandon(request); return }
            encodeQueue.async { [weak self] in
                let result = Result { try ClipboardCodec.encode(items: snapshot, format: request.format) }
                DispatchQueue.main.async { self?.finish(request, snapshot: snapshot, result: result) }
            }
        } catch {
            fallback(request, reason: error.localizedDescription)
        }
    }

    /// Materialize every representation before changing the clipboard. Abort
    /// rather than discarding a lazy or unavailable representation.
    private func captureClipboard() throws -> [[Representation]] {
        guard let items = pasteboard.pasteboardItems, !items.isEmpty else { throw SnapshotError.unavailable }
        var snapshot: [[Representation]] = []
        var bytes = 0
        for item in items {
            var representations: [Representation] = []
            for type in item.types {
                guard let data = item.data(forType: type) else { throw SnapshotError.unavailable }
                bytes += data.count
                guard bytes <= ClipboardCodec.snapshotLimit else { throw SnapshotError.tooLarge }
                representations.append(Representation(type: type.rawValue, data: data))
            }
            guard !representations.isEmpty else { throw SnapshotError.unavailable }
            snapshot.append(representations)
        }
        return snapshot
    }

    private func finish(_ request: Request, snapshot: [[Representation]], result: Result<String, Error>) {
        guard valid(request) else { abandon(request); return }
        switch result {
        case .failure(let error): fallback(request, reason: error.localizedDescription)
        case .success(let encoded):
            guard let events = makePasteEvents(request), let restored = makeItems(snapshot) else {
                fallback(request, reason: "Could not prepare a safe paste.")
                return
            }
            let temporary = NSPasteboardItem()
            guard temporary.setString(encoded, forType: .string), valid(request) else {
                fallback(request, reason: "Could not prepare encoded text.")
                return
            }
            let clearedCount = pasteboard.clearContents()
            guard pasteboard.writeObjects([temporary]) else {
                if pasteboard.changeCount == clearedCount {
                    _ = pasteboard.writeObjects(restored)
                }
                pending = nil
                settings.detail = "Could not replace clipboard. Try pasting again."
                return
            }
            replacement = Replacement(pid: request.pid, ownerCount: pasteboard.changeCount, original: snapshot)
            pending = nil
            // Target the original process rather than whichever app might
            // become frontmost while the image is being encoded.
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == request.pid {
                events.0.postToPid(request.pid)
                events.1.postToPid(request.pid)
                settings.detail = "Converted image · \(ByteCountFormatter.string(fromByteCount: Int64(encoded.utf8.count), countStyle: .file))"
                scheduleRestore()
            } else {
                restoreClipboard()
                settings.detail = "Paste canceled because the active app changed."
            }
        }
    }

    private func makeItems(_ snapshot: [[Representation]]) -> [NSPasteboardItem]? {
        var result: [NSPasteboardItem] = []
        for representations in snapshot {
            let item = NSPasteboardItem()
            for rep in representations {
                guard item.setData(rep.data, forType: NSPasteboard.PasteboardType(rep.type)) else { return nil }
            }
            result.append(item)
        }
        return result
    }

    private func makePasteEvents(_ request: Request) -> (CGEvent, CGEvent)? {
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: request.key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: request.key, keyDown: false)
        else { return nil }
        for event in [down, up] {
            event.flags = request.flags
            event.setIntegerValueField(.eventSourceUserData, value: marker)
        }
        return (down, up)
    }

    private func fallback(_ request: Request, reason: String) {
        guard valid(request) else { abandon(request); return }
        pending = nil
        settings.detail = "Original paste used. " + reason
        if let events = makePasteEvents(request) {
            events.0.postToPid(request.pid)
            events.1.postToPid(request.pid)
        } else {
            settings.detail = "Paste canceled. " + reason
            NSSound.beep()
        }
    }

    private func abandon(_ request: Request) {
        if pending?.id == request.id {
            pending = nil
            settings.detail = "Paste canceled because the clipboard or active app changed."
        }
    }

    private func scheduleRestore() {
        restoreTimer?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.restoreClipboard() }
        restoreTimer = task
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.restoreDelay, execute: task)
    }

    /// Never overwrite a new copy from the user or another application.
    private func restoreClipboard() {
        restoreTimer?.cancel()
        restoreTimer = nil
        guard let active = replacement else { return }
        replacement = nil
        guard pasteboard.changeCount == active.ownerCount else { return }
        guard let restored = makeItems(active.original), pasteboard.changeCount == active.ownerCount else {
            settings.detail = "Original clipboard could not be restored."
            return
        }
        pasteboard.clearContents()
        if !pasteboard.writeObjects(restored) {
            settings.detail = "Original clipboard could not be restored."
        }
    }

    private enum SnapshotError: LocalizedError {
        case unavailable, tooLarge
        var errorDescription: String? {
            switch self {
            case .unavailable: return "An original clipboard representation was unavailable."
            case .tooLarge: return "Clipboard exceeds the 64 MB safety limit."
            }
        }
    }
}
