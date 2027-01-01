import JBCore
import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct IPABrowser: View {
    private static let inspector = PackageInspector()
    private static let library = IPALibrary(file: URL.applicationSupportDirectory
        .appendingPathComponent("KaiSideloading/apps.json"))

    private enum Work: Equatable {
        case load, inspect(URL), save(LibraryApp), remove(String), clear
    }

    @State private var work: Work? = .load
    @State private var picking = false
    @State private var report: IPAInspection?
    @State private var saved = [LibraryApp]()
    @State private var failedLoad = false
    @State private var errorText: String?
    @State private var confirm: Work?

    var body: some View {
        List {
            Section {
                Button { picking = true } label: {
                    Label("Open IPA", systemImage: "doc.badge.plus")
                }
                if work != nil { ProgressView("Reading or updating local data…") }
                if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } footer: {
                Text("Choose a downloaded .ipa file. The inspector reads metadata without running or installing the app.")
            }
            if let report {
                Section {
                    AppSummary(app: report.app, icon: report.icon)
                    let existing = saved.first { $0.id.lowercased() == report.app.id.lowercased() }
                    if existing == report.app {
                        Label("Saved in library", systemImage: "bookmark.fill")
                    } else {
                        Button(existing == nil ? "Save summary" : "Replace saved summary") {
                            if existing == nil { work = .save(report.app) }
                            else { confirm = .save(report.app) }
                        }.disabled(failedLoad)
                    }
                } header: {
                    Text("Selected app")
                } footer: {
                    Text("Minimum iOS comes from the file. It cannot establish device support.")
                }
                ProfileDetails(resource: report.profile)
            }
            Section {
                if failedLoad {
                    Button("Retry loading library") { work = .load }
                    Button("Reset library", role: .destructive) { confirm = .clear }
                } else if saved.isEmpty && work == nil {
                    Text("No saved summaries yet.").foregroundStyle(.secondary)
                } else {
                    ForEach(saved) { app in
                        NavigationLink {
                            List { AppSummary(app: app) }.navigationTitle("Saved summary")
                        } label: {
                            VStack(alignment: .leading) {
                                Text(app.name).font(.headline)
                                Text("\(app.version) · \(app.bundleIdentifier)").font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions {
                            Button("Remove", role: .destructive) { confirm = .remove(app.id) }
                        }
                        .accessibilityAction(named: "Remove summary") { confirm = .remove(app.id) }
                    }
                }
            } header: {
                Text("Library")
            } footer: {
                Text("Only app details and the inspection date are saved. The archive, icon, file location and profile stay out of the library.")
            }
        }
        .navigationTitle("IPA inspector")
        .disabled(work != nil)
        // Some Files providers offer IPA archives only as generic data.
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url):
                report = nil
                work = .inspect(url)
            case .failure(let error):
                errorText = error.localizedDescription
            }
        }
        .confirmationDialog("Change saved summaries?", isPresented: Binding(
            get: { confirm != nil }, set: { if !$0 { confirm = nil } }
        ), titleVisibility: .visible, presenting: confirm) { action in
            switch action {
            case .save:
                Button("Replace previous summary", role: .destructive) { work = action }
            case .clear:
                Button("Delete all saved summaries", role: .destructive) { work = action }
            case .remove:
                Button("Remove this summary", role: .destructive) { work = action }
            default: EmptyView()
            }
        }
        .task(id: work) {
            if let work { await run(work) }
        }
    }

    @MainActor private func run(_ action: Work) async {
        errorText = nil
        defer { work = nil }
        do {
            switch action {
            case .load:
                saved = try await Self.library.load()
                failedLoad = false
            case .inspect(let url):
                report = try await Self.inspector.inspectIPA(url)
            case .save(let app):
                saved = try await Self.library.save(app)
            case .remove(let id):
                saved = try await Self.library.remove(id: id)
            case .clear:
                try await Self.library.clear()
                saved = []
                failedLoad = false
            }
        } catch is CancellationError {
            return
        } catch {
            if action == .load { failedLoad = true }
            errorText = error.localizedDescription
        }
    }
}

struct AppSummary: View {
    let app: LibraryApp
    var icon: IPAResource<Data>?

    var body: some View {
        HStack {
            if case .available(let bytes)? = icon, let image = UIImage(data: bytes) {
                Image(uiImage: image).resizable().scaledToFit().frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 12)).accessibilityHidden(true)
            } else {
                Image(systemName: "app.dashed").font(.largeTitle).accessibilityHidden(true)
            }
            VStack(alignment: .leading) {
                Text(app.name).font(.headline)
                Text(app.bundleIdentifier).font(.caption).textSelection(.enabled)
            }
        }
        if case .unavailable(let reason)? = icon { Text(reason).font(.footnote) }
        LabeledContent("Version", value: app.version)
        LabeledContent("Build", value: app.build)
        LabeledContent("Minimum iOS", value: app.minimumOS ?? "Unspecified")
        LabeledContent("Inspected", value: app.addedAt.formatted())
    }
}

private struct ProfileDetails: View {
    let resource: IPAResource<ProvisioningSummary>
    var body: some View {
        Section {
            switch resource {
            case .absent: Text("No embedded profile found.")
            case .unavailable(let message):
                Label(message, systemImage: "exclamationmark.triangle")
            case .available(let profile):
                if let name = profile.name { LabeledContent("Name", value: name) }
                if let team = profile.teamIdentifier { LabeledContent("Team", value: team) }
                if let expiry = profile.expirationDate {
                    LabeledContent("Expires", value: expiry.formatted())
                }
                DisclosureGroup("Profile entitlement keys (\(profile.entitlementKeys.count))") {
                    ForEach(profile.entitlementKeys, id: \.self) { Text($0).font(.caption.monospaced()) }
                }
                ForEach(profile.certificates.indices, id: \.self) { i in
                    let cert = profile.certificates[i]
                    DisclosureGroup(cert.subject ?? "Certificate \(i + 1)") {
                        if let expiry = cert.expirationDate {
                            LabeledContent("Expires", value: expiry.formatted())
                        }
                        Text("SHA-256").font(.caption)
                        Text(cert.sha256).font(.caption.monospaced()).textSelection(.enabled)
                    }
                }
            }
        } header: {
            Text("Provisioning profile")
        } footer: {
            Text("These fields are unverified. They do not prove who signed the app or which entitlements its executable has.")
        }
    }
}
