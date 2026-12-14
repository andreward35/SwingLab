import SwiftUI
import UIKit

/// The app's own record of what happened, kept on the phone. Nobody can build or debug this app on
/// a Mac, so when something goes wrong on a real iPhone this record is how it gets described.
/// It never leaves the phone unless the owner copies or shares it from the Diagnostics screen.
enum Diagnostics {
    private static let queue = DispatchQueue(label: "swinglab.diagnostics")
    // Only touched on `queue`.
    private static var buffer = LogBuffer(text: (try? String(contentsOf: fileURL, encoding: .utf8)) ?? "")

    private static let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var folder = base.appendingPathComponent("Diagnostics", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder.appendingPathComponent("log.txt")
    }()

    /// Records one event. Safe to call from any thread. Pass events and numbers only.
    static func note(_ event: String) {
        let now = Date()
        queue.async {
            buffer.add(event, at: now)
            try? buffer.text.write(to: fileURL, atomically: true, encoding: .utf8)
        }
    }

    static func text(newestFirst: Bool = false) -> String {
        queue.sync { newestFirst ? buffer.newestFirst : buffer.text }
    }

    static func clear() {
        queue.sync {
            buffer.clear()
            try? FileManager.default.removeItem(at: fileURL)
        }
    }

    /// Written once each time the app starts: which build, which iOS, which model of iPhone.
    static func noteLaunch() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { raw in
            String(decoding: raw.prefix(while: { $0 != 0 }), as: UTF8.self)
        }
        note("Started: SwingLab \(version) (\(build)), iOS \(UIDevice.current.systemVersion), \(model)")
    }
}

/// Settings > Diagnostics: the record, with a way to send it.
struct DiagnosticsView: View {
    @State private var shown = ""
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("What the app did, newest first. If something goes wrong, send this. It stays on this iPhone unless you copy or share it, and it never contains video, sound or your name.")
                    .font(.footnote)
                    .foregroundStyle(Theme.secondaryText)

                HStack(spacing: 10) {
                    Button {
                        UIPasteboard.general.string = Diagnostics.text()
                        copied = true
                    } label: {
                        Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    ShareLink(item: Diagnostics.text()) {
                        Label("Share", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    Button {
                        Diagnostics.clear()
                        shown = ""
                        copied = false
                    } label: {
                        Label("Clear", systemImage: "trash")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }

                Text(shown.isEmpty ? "Nothing recorded yet." : shown)
                    .font(.caption2.monospaced())
                    .foregroundStyle(Theme.text)
                    .textSelection(.enabled)
                    .card(padding: 12)
            }
            .padding(16)
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle("Diagnostics")
        .navigationBarTitleDisplayMode(.inline)
        .task { shown = Diagnostics.text(newestFirst: true) }
    }
}
