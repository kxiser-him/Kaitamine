import SwiftUI

struct BuildFeedback: View {
    @State private var area = "IPA inspector"
    @State private var notes = ""
    private let areas = ["IPA inspector", "Library", "Packages", "Device diagnostics", "Other"]
    private var build: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "unknown"
        let number = info?["CFBundleVersion"] as? String ?? "unknown"
        return "KaiSideloading \(version) (\(number))"
    }
    var body: some View {
        Form {
            Section {
                Text(build).font(.headline)
                Picker("Feature", selection: $area) {
                    ForEach(areas, id: \.self) { Text($0) }
                }
                TextField("Steps, expected result and what happened", text: $notes, axis: .vertical)
                    .lineLimit(4...12)
            } footer: {
                Text("Leave out personal details, credentials and identifiers. Your notes stay here until you choose where to share them. Leaving this screen clears the draft.")
            }
            Section {
                ShareLink(item: "\(build)\n\(area)\n\(notes)") {
                    Label("Share feedback", systemImage: "square.and.arrow.up")
                }.disabled(notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .navigationTitle("Test feedback")
    }
}
