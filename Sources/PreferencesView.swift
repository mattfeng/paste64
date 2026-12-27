import AppKit
import SwiftUI

struct PreferencesView: View {
    @ObservedObject var settings: Settings
    let engine: PasteEngine
    @State private var selection: String?

    private var statusColor: Color {
        if !settings.enabled { return .secondary }
        return settings.ready ? .green : .orange
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .center, spacing: 14) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 26, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(width: 52, height: 52)
                        .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 13))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Paste64").font(.system(size: 25, weight: .semibold))
                        HStack(spacing: 6) {
                            Circle().fill(statusColor).frame(width: 8, height: 8)
                            Text(settings.status).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                    Toggle("Enable conversion", isOn: $settings.enabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel("Enable image conversion")
                        .help("Enable or pause image conversion")
                }

                if settings.enabled && !settings.ready {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("Allow keyboard access").font(.headline)
                        Text("Paste64 needs Accessibility permission to intercept and replay Command–V. Input Monitoring may also be required.")
                            .font(.callout).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Grant access…") { engine.requestPermissions() }
                                .controlSize(.regular)
                            Button("Input Monitoring…") { engine.openInputMonitoring() }
                                .controlSize(.regular)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                }

                VStack(alignment: .leading, spacing: 9) {
                    Text("Convert in").font(.headline)
                    Text("Only these applications receive encoded images.")
                        .font(.callout).foregroundStyle(.secondary)
                    ZStack {
                        List(selection: $selection) {
                            ForEach(settings.apps) { app in
                                HStack(spacing: 10) {
                                    Image(nsImage: app.icon)
                                        .resizable().scaledToFit()
                                        .frame(width: 30, height: 30)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(app.name).font(.system(size: 13, weight: .medium))
                                        Text(app.id).font(.system(size: 10))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .padding(.vertical, 4)
                                .tag(app.id)
                            }
                        }
                        .listStyle(.inset)
                        if settings.apps.isEmpty {
                            Text("No applications selected")
                                .font(.callout).foregroundStyle(.secondary)
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(height: 154)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1))
                    HStack(spacing: 9) {
                        Button { settings.chooseApps() } label: {
                            Label("Add app…", systemImage: "plus")
                        }
                        Button {
                            if let selection { settings.apps.removeAll { $0.id == selection } }
                            selection = nil
                        } label: {
                            Label("Remove", systemImage: "minus")
                        }
                        .disabled(selection == nil)
                        Spacer()
                        Button("Restore defaults") {
                            settings.apps = TargetApp.defaults
                            selection = nil
                        }
                        .buttonStyle(.link)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Paste as").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Picker("Paste as", selection: $settings.format) {
                            ForEach(PasteFormat.allCases) { format in
                                Text(format.label).tag(format)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 198)
                    }
                    Text(settings.format == .raw
                         ? "Insert the encoded image bytes as plain text."
                         : "Include the image media type as a data URL.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Text("Restore clipboard after").font(.system(size: 13, weight: .medium))
                        Spacer()
                        Picker("Restore clipboard after", selection: $settings.restoreDelay) {
                            Text("0.5 sec").tag(0.5)
                            Text("1 sec").tag(1.0)
                            Text("2 sec").tag(2.0)
                        }
                        .labelsHidden()
                        .frame(width: 115)
                    }
                }

                Divider()

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "lock.shield").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Local only. Text pastes are unchanged.")
                            .font(.callout).foregroundStyle(.secondary)
                        if !settings.detail.isEmpty {
                            Text(settings.detail)
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: 455, height: 545)
    }
}
