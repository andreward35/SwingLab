import Foundation
import SwiftData
import SwiftUI

/// Folders that hold the golfer's swings. Each one is encrypted while the phone is locked and
/// left out of iCloud and computer backups, so a swing exists only on this iPhone.
enum PrivateStorage {
    /// Creates the folder if needed and marks it protected and not backed up.
    @discardableResult
    static func prepare(_ directory: URL) -> URL {
        let files = FileManager.default
        if !files.fileExists(atPath: directory.path) {
            try? files.createDirectory(at: directory, withIntermediateDirectories: true,
                                       attributes: [.protectionKey: FileProtectionType.complete])
        }
        try? files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: directory.path)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return directory
    }

    /// Gives everything already inside the folder the strongest protection. New files normally take
    /// it from the folder; this catches any the system created with its own default.
    static func protectContents(of directory: URL) {
        let files = FileManager.default
        guard let items = files.enumerator(at: directory, includingPropertiesForKeys: nil) else { return }
        for case let item as URL in items {
            try? files.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: item.path)
        }
    }
}

/// The saved swings: measurements and body tracking. They live in their own folder so they get
/// the same protection as the videos.
@Observable
final class SwingStore {
    static let shared = SwingStore()

    /// Nil when the saved swings can't be read, which is expected if the phone is still locked.
    private(set) var container: ModelContainer?

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("SwingData", isDirectory: true)
    }

    private init() {
        Diagnostics.noteLaunch()
        open()
    }

    /// Opens the saved swings if they aren't open yet.
    func open() {
        guard container == nil else { return }
        PrivateStorage.prepare(VideoStore.directory)
        let folder = PrivateStorage.prepare(Self.directory)
        let configuration = ModelConfiguration(url: folder.appendingPathComponent("swings.store"),
                                               cloudKitDatabase: .none)
        do {
            container = try ModelContainer(for: Swing.self, configurations: configuration)
            PrivateStorage.protectContents(of: folder)
            Diagnostics.note("Saved swings opened")
        } catch {
            // The full error, not its one-line summary, which for this kind of store says nothing.
            let detail = error as NSError
            Diagnostics.note("Saved swings could not be opened: \(detail.domain) \(detail.code): \(String("\(error)".prefix(200)))")
        }
    }

    /// Called when the app leaves the screen, to cover files written since it opened.
    func protectNewFiles() {
        guard container != nil else { return }
        let folder = Self.directory
        Task.detached(priority: .utility) {
            PrivateStorage.protectContents(of: folder)
        }
    }
}

/// Shows the app once the saved swings can be read.
struct StoreGate: View {
    @State private var store = SwingStore.shared
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let container = store.container {
                RootView()
                    .modelContainer(container)
            } else {
                // Locked is the expected reason. If the phone says its files are readable, something
                // else is wrong, and saying "locked" would send the owner the wrong way.
                let locked = !UIApplication.shared.isProtectedDataAvailable
                VStack(spacing: 16) {
                    Image(systemName: locked ? "lock.fill" : "exclamationmark.triangle.fill")
                        .font(.largeTitle)
                        .foregroundStyle(Theme.secondaryText)
                    Text(locked ? "Your swings are locked" : "Your swings couldn't be opened")
                        .font(.title3.bold())
                        .foregroundStyle(Theme.text)
                    Text(locked
                         ? "Swings can only be read while the iPhone is unlocked. If you have just unlocked it, try again."
                         : "The iPhone is unlocked, so something else is wrong. Nothing has been deleted. Try again; if it stays like this, share the diagnostics.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.secondaryText)
                        .multilineTextAlignment(.center)
                    Button("Try again") { store.open() }
                        .buttonStyle(PrimaryButtonStyle())
                    // The Diagnostics screen sits behind this one, so it is offered here too.
                    ShareLink(item: Diagnostics.text()) {
                        Label("Share diagnostics", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.background.ignoresSafeArea())
            }
        }
        .onChange(of: phase) { _, now in
            if now == .active { store.open() }
            if now == .background { store.protectNewFiles() }
        }
        // The phone says when its files become readable after an unlock.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            store.open()
        }
    }
}
