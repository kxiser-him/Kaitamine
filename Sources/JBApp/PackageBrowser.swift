import SwiftUI
import UniformTypeIdentifiers
import JBCore

struct PackageBrowser: View {
    let firmware: FirmwareVersion
    private static let inspector = PackageInspector()
    private static let store = PlanStore(file: URL.applicationSupportDirectory.appendingPathComponent("KaiSideloading/plan.json"))

    private enum Work: Equatable {
        case restore, load(URL), preview, save, clear

        var title: String {
            switch self {
            case .restore: return "Checking saved plan…"
            case .load: return "Reading index…"
            case .preview: return "Checking dependencies…"
            case .save: return "Saving plan…"
            case .clear: return "Removing plan…"
            }
        }
    }

    @State private var work: Work? = .restore
    @State private var index: RepositoryIndex?
    @State private var selection: Set<String> = []
    @State private var preview: PackagePlan?
    @State private var saved: PackagePlan?
    @State private var restoreFailed = false
    @State private var message: String?
    @State private var picking = false
    @State private var confirmClear = false
    @State private var confirmReplace = false

    var body: some View {
        List {
            Section {
                Button { picking = true } label: {
                    Label("Open JSON index", systemImage: "doc.badge.plus")
                }
                if let work { ProgressView(work.title) }
                if let message {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).accessibilityLabel(Text("Error. \(message)"))
                }
            } footer: {
                Text("Choose a local repository index up to 1 MiB. The app never contacts its source URL.")
            }
            if saved != nil || restoreFailed {
                Section("Saved on this device") {
                    if let saved {
                        NavigationLink {
                            PlanDetails(plan: saved)
                        } label: {
                            Label(saved.label, systemImage: "bookmark.fill")
                        }
                    } else {
                        Text("The previous plan could not be restored.")
                        Button("Retry") { work = .restore }
                    }
                    Button("Remove saved plan", role: .destructive) { confirmClear = true }
                }
            }
            if let index {
                if !index.packages.isEmpty {
                    Section("Selection") {
                        Button("Preview plan (\(selection.count))") { work = .preview }
                            .disabled(selection.isEmpty)
                        if let preview {
                            NavigationLink("Review dependency order") { PlanDetails(plan: preview) }
                            Button("Save this plan") {
                                if saved != nil || restoreFailed { confirmReplace = true }
                                else { work = .save }
                            }
                        }
                    }
                }
                Section {
                    if index.packages.isEmpty { Text("This index contains no packages.") }
                    ForEach(index.packages, id: \.identifier) { item in
                        HStack {
                            Button {
                                if !selection.insert(item.identifier).inserted { selection.remove(item.identifier) }
                                preview = nil
                                message = nil
                            } label: {
                                Image(systemName: selection.contains(item.identifier) ? "checkmark.circle.fill" : "circle")
                                    .frame(width: 44, height: 44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel(Text("Select \(item.name)"))
                            .accessibilityValue(Text(selection.contains(item.identifier) ? "Selected" : "Unselected"))
                            NavigationLink {
                                PackageDetails(item: item)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(item.name)
                                    Text("\(item.identifier) · \(item.version)").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                } header: {
                    Text(index.label)
                } footer: {
                    Text("Source listed by the file: \(index.sourceURL.host ?? "Unknown"). Select circles to plan together or open a package to check its file.")
                }
            } else if work == nil {
                Section {
                    Label("No index open", systemImage: "shippingbox")
                    Text("Open an index to inspect package details, select packages and preview their dependencies.")
                        .foregroundStyle(.secondary)
                }
            }
            Section("Installation") {
                if case .unavailable(let reason) = UnavailableInstaller().capability {
                    Label(reason, systemImage: "lock.fill")
                }
            }
        }
        .disabled(work != nil)
        .navigationTitle("Packages")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let url):
                preview = nil
                work = .load(url)
            case .failure(let error): message = error.localizedDescription
            }
        }
        .confirmationDialog("Remove the local plan?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Remove plan", role: .destructive) { work = .clear }
        }
        .confirmationDialog("Replace the saved plan?", isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Replace plan", role: .destructive) { work = .save }
        }
        .task(id: work) {
            if let work { await run(work) }
        }
    }

    @MainActor
    private func run(_ action: Work) async {
        message = nil
        defer { work = nil }
        do {
            switch action {
            case .restore:
                saved = try await Self.store.restore(firmware: firmware)
                restoreFailed = false
            case .load(let url):
                let loaded = try await Self.inspector.load(url)
                try Task.checkCancellation()
                index = loaded
                selection.removeAll()
                preview = nil
            case .preview:
                guard let index else { return }
                preview = try await Self.inspector.preview(index: index, selection: selection, firmware: firmware)
            case .save:
                guard let preview else { return }
                try await Self.store.save(preview)
                saved = preview
                restoreFailed = false
                self.preview = nil
            case .clear:
                try await Self.store.clear()
                saved = nil
                restoreFailed = false
            }
        } catch is CancellationError {
            return
        } catch {
            if action == .restore { restoreFailed = true }
            if case .load = action, index != nil {
                message = error.localizedDescription + " The previous index remains open."
            } else {
                message = error.localizedDescription
            }
        }
    }
}

struct PlanDetails: View {
    let plan: PackagePlan

    var body: some View {
        List {
            Section("Requested packages") {
                Text(plan.requested.joined(separator: ", "))
                Text("Metadata plan only. Files have not been installed or authenticated.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Dependencies first") {
                ForEach(plan.ordered.indices, id: \.self) { position in
                    let item = plan.ordered[position]
                    NavigationLink {
                        PackageDetails(item: item)
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("\(position + 1). \(item.identifier) · \(item.version)").font(.headline)
                            if !item.depends.isEmpty {
                                Label(item.depends.joined(separator: ", "), systemImage: "arrow.turn.down.right")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .accessibilityLabel(Text("Requires \(item.depends.joined(separator: ", "))"))
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Package plan")
    }
}
