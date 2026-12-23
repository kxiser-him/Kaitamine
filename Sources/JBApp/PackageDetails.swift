import SwiftUI
import UniformTypeIdentifiers
import JBCore

struct PackageDetails: View {
    let item: PackageManifest

    private enum Outcome {
        case matched
        case failed(String)
    }

    @State private var choosing = false
    @State private var file: URL?
    @State private var outcome: Outcome?

    var body: some View {
        List {
            Section("Metadata") {
                LabeledContent("Identifier", value: item.identifier)
                LabeledContent("Version", value: item.version)
                LabeledContent("Architecture", value: item.architecture)
                if let minimum = item.minimumIOS { LabeledContent("Minimum iOS", value: minimum) }
                if let maintainer = item.maintainer { LabeledContent("Maintainer", value: maintainer) }
                if let description = item.description { Text(description) }
                if let bytes = item.downloadSize { LabeledContent("File size", value: "\(bytes) bytes") }
                switch UnavailableInstaller().state(of: item.identifier) {
                case .unknown: LabeledContent("Installed state", value: "Unknown")
                case .absent: LabeledContent("Installed state", value: "Absent")
                case .installed(let version): LabeledContent("Installed version", value: version)
                }
            }
            Section("Dependencies") {
                if item.depends.isEmpty { Text("None declared").foregroundStyle(.secondary) }
                ForEach(item.depends, id: \.self) { dependency in
                    LabeledContent(dependency, value: item.requirements?[dependency] ?? "Any version")
                }
            }
            if !item.conflicts.isEmpty {
                Section("Conflicts") {
                    ForEach(item.conflicts, id: \.self) { id in Text(id) }
                }
            }
            Section {
                if let digest = item.sha256 {
                    Text(digest).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    if file != nil {
                        ProgressView("Checking file…")
                        Button("Cancel check", role: .cancel) { file = nil }
                    } else {
                        Button("Check local file") {
                            outcome = nil
                            choosing = true
                        }
                    }
                    switch outcome {
                    case .matched:
                        Label("Selected bytes matched the declared checksum.", systemImage: "checkmark.circle")
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
                    case nil:
                        EmptyView()
                    }
                } else {
                    Text("No SHA-256 checksum supplied. File verification is unavailable.")
                }
            } header: {
                Text("SHA-256")
            } footer: {
                Text("Matching the index does not verify who published the file. The app reads the file without opening it as a package.")
            }
        }
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): file = url
            case .failure(let error): outcome = .failed(error.localizedDescription)
            }
        }
        .task(id: file) {
            guard let selected = file else { return }
            do {
                try await PackageInspector().verify(selected, for: item)
                try Task.checkCancellation()
                guard file == selected else { return }
                outcome = .matched
            } catch is CancellationError {
                return
            } catch {
                guard file == selected, !Task.isCancelled else { return }
                outcome = .failed(error.localizedDescription)
            }
            file = nil
        }
    }
}
