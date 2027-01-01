import OSLog
import SwiftUI
import JBCore

@main
struct JBApp: App {
    var body: some Scene {
        WindowGroup {
            StatusView()
        }
    }
}

struct StatusView: View {
    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "JBApp", category: "Diagnostics")
    @State private var history = DiagnosticHistory()

    var body: some View {
        NavigationStack {
            List {
                if let snapshot = history.entries.first {
                    let result = snapshot.compatibility
                    let device = result.device
                    Section {
                        NavigationLink {
                            IPABrowser()
                        } label: {
                            Label("IPA inspector", systemImage: "doc.text.magnifyingglass")
                        }
                        NavigationLink {
                            PackageBrowser(firmware: result.firmware)
                        } label: {
                            Label("Packages", systemImage: "shippingbox")
                        }
                    }
                    Section {
                        Label("Inspection only", systemImage: "lock.fill").font(.headline)
                        Text("Signing, installation and device unlock are unavailable.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Section("Device") {
                        if !device.hasIPhoneIdentifier {
                            Label("Could not identify this iPhone.", systemImage: "exclamationmark.triangle")
                        }
                        LabeledContent("Model", value: device.marketingName ?? "Unlisted")
                        LabeledContent("Identifier", value: device.machineIdentifier)
                        LabeledContent("Chip family", value: device.socFamily == .unknown ? "Unknown" : device.socFamily.rawValue.uppercased())
                        if device.isSimulated {
                            Label("Simulator identity", systemImage: "desktopcomputer").foregroundStyle(.orange)
                        }
                    }
                    Section("Firmware") {
                        LabeledContent(device.isSimulated ? "Simulated iOS" : "iOS", value: result.firmware.displayString)
                        if result.firmware.buildNumber == nil {
                            Text(device.isSimulated ? "Device build unavailable in Simulator." : "System build number unavailable.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        LabeledContent("Tracked versions", value: "27.0–27.3")
                    }
                    Section("Compatibility") {
                        LabeledContent("Research status", value: result.summary)
                        switch result.verification {
                        case .verified(let source):
                            LabeledContent("Source", value: source)
                        case .unverifiedDefault:
                            LabeledContent("Confidence", value: "Unverified")
                        }
                        Text(result.notes).font(.footnote).foregroundStyle(.secondary)
                    }
                    Section("Diagnostics") {
                        CheckRows(snapshot: snapshot)
                        NavigationLink {
                            List(history.entries) { entry in
                                NavigationLink {
                                    List { CheckRows(snapshot: entry) }
                                        .navigationTitle("Diagnostic details")
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(entry.timestamp, style: .time)
                                        Text("\(entry.attentionCount) checks need attention")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            .navigationTitle("Session log")
                        } label: {
                            Label("Session log", systemImage: "clock")
                        }
                    }
                } else {
                    ProgressView("Reading device information…")
                }
            }
            .navigationTitle("KaiSideloading")
            .task { if history.entries.isEmpty { refresh() } }
            .refreshable { await refresh() }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    NavigationLink {
                        BuildFeedback()
                    } label: {
                        Label("Test feedback", systemImage: "bubble.left")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: refresh) {
                        Label("Refresh diagnostics", systemImage: "arrow.clockwise")
                    }
                }
            }
        }
    }

    @MainActor
    private func refresh() {
        let snapshot = StatusSnapshot()
        history.record(snapshot)
        Self.logger.info("Checks requiring attention: \(snapshot.attentionCount, privacy: .public)")
    }
}

private struct CheckRows: View {
    let snapshot: StatusSnapshot

    var body: some View {
        ForEach(snapshot.checks) { result in
            HStack(alignment: .top) {
                Image(systemName: result.passed ? "checkmark.circle" : "exclamationmark.triangle")
                    .foregroundStyle(result.passed ? Color.green : Color.orange)
                    .accessibilityLabel(Text(result.passed ? "Check passed" : "Attention"))
                VStack(alignment: .leading) {
                    Text(result.name).font(.subheadline)
                    Text(result.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}
