import SwiftUI
import SwiftData
import AVFoundation

/// Takes the sound out of a saved clip, leaving the picture untouched (no re-encoding).
enum SoundRemover {
    /// Returns true if the clip now has no sound. On any failure the original file is left alone.
    @discardableResult
    static func strip(fileName: String) async -> Bool {
        let source = VideoStore.url(for: fileName)
        let temp: URL
        switch await SoundStrip.silentCopy(of: source) {
        case .alreadySilent:
            return true
        case .failed(let why):
            Diagnostics.note("Sound removal failed: \(why)")
            return false
        case .made(let url, let startsAt):
            if startsAt > 0.001 {
                Diagnostics.note(String(format: "Sound removal: the picture starts %.3f s into the clip", startsAt))
            }
            temp = url
        }
        // Swap the silent copy in for the original only once it is complete, and only if the
        // original is still there: a swing deleted meanwhile must not get its video back.
        guard FileManager.default.fileExists(atPath: source.path),
              (try? FileManager.default.replaceItemAt(source, withItemAt: temp)) != nil else {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
        VideoStore.protect(fileName)
        return true
    }

    private static let pendingKey = "soundStillToRemove"

    /// Removes the sound, and if that fails remembers the clip so it is tried again later.
    /// Without this a clip whose sound couldn't be removed once would keep it for good.
    @MainActor
    static func stripOrRemember(fileName: String) async -> Bool {
        let done = await strip(fileName: fileName)
        var waiting = UserDefaults.standard.stringArray(forKey: pendingKey) ?? []
        waiting.removeAll { $0 == fileName }
        if !done { waiting.append(fileName) }
        UserDefaults.standard.set(waiting, forKey: pendingKey)
        return done
    }

    /// Tries again for clips whose sound couldn't be removed last time. Called when the app opens.
    @MainActor
    static func retryWaiting() async {
        let waiting = UserDefaults.standard.stringArray(forKey: pendingKey) ?? []
        guard !waiting.isEmpty, !UserDefaults.standard.bool(forKey: "keepClipSound") else { return }
        var settled: Set<String> = []
        for fileName in waiting {
            guard FileManager.default.fileExists(atPath: VideoStore.url(for: fileName).path) else {
                settled.insert(fileName)        // the clip is gone: nothing left to do
                continue
            }
            if await strip(fileName: fileName) { settled.insert(fileName) }
        }
        // Read again before writing: a clip may have joined the list while these were being done.
        let still = (UserDefaults.standard.stringArray(forKey: pendingKey) ?? []).filter { !settled.contains($0) }
        UserDefaults.standard.set(still, forKey: pendingKey)
        Diagnostics.note("Sound removal: tried \(waiting.count) waiting clips again, \(still.count) still waiting")
    }
}

/// What SwingLab does with video, sound and measurements, and the controls over them.
struct PrivacyView: View {
    @Environment(\.modelContext) private var context
    @Query private var swings: [Swing]
    @AppStorage("keepClipSound") private var keepSound = false
    @AppStorage("courseMode") private var courseMode = false
    @State private var confirmDelete = false

    private func fact(_ title: String, _ detail: String, _ symbol: String) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.bold())
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: symbol)
        }
        .padding(.vertical, 2)
    }

    var body: some View {
        List {
            Section {
                fact("Your video stays on this iPhone",
                     "Swings are filmed, measured and stored here. SwingLab has no server and never uploads video, sound or measurements.",
                     "iphone")
                fact("No account, no tracking, no ads",
                     "There is no sign-in, no analytics and no advertising code in the app.",
                     "person.crop.circle.badge.xmark")
                fact("Locked with your passcode",
                     "When the phone has a passcode, saved clips and measurements are encrypted and can't be read while it is locked.",
                     "lock.fill")
                fact("Not in your backups",
                     "Swings are left out of iCloud and computer backups, so no copy exists anywhere else. A new or erased phone starts empty; export the clips you want to keep.",
                     "icloud.slash")
                fact("Camera only in range mode or while recording",
                     "The camera runs only on the recording screens and stops when you leave them.",
                     "video.fill")
                fact("One internet request, unless you add a GolfKit key",
                     "To confirm a new month for the free allowance, the app asks apple.com for the date. Nothing about you or your swings is sent.",
                     "network")
                fact(courseMode ? "Course mode is on" : "Course mode is off",
                     courseMode
                     ? "On the course, the app reads where you are to work out yards to the green, on this iPhone. Where you are is never sent anywhere. The greens and tees you mark on a course of your own are kept on this iPhone only, out of backups like your swings. Only if you add a GolfKit key and fetch a course does the app contact GolfKit: it sends the name you search for, the course and tees you choose, and the key, and keeps that course on this iPhone only as GolfKit's licence allows."
                     : "Turned on in Settings, it would read where you are, on this iPhone only, to give yards to the green. While it is off the app does not ask where you are, and nothing is sent to anyone.",
                     "flag")
                fact("Sharing is always your choice",
                     "A clip leaves the app only when you export or share it yourself.",
                     "square.and.arrow.up")
            } header: {
                Text("What happens to your data")
            }

            Section {
                Toggle("Keep sound in saved clips", isOn: $keepSound)
            } footer: {
                Text("The microphone is used to hear the club strike the ball. With this off, the sound is removed from each clip once it has been measured, so nearby conversations aren't stored. Clips saved without being measured keep their sound until they are.")
            }

            Section {
                fact("The 3D figure's body model",
                     "The figure in the 3D view is worked out on this iPhone by a body model from Google's MediaPipe project, used under the Apache License 2.0 and rewritten to run here. Nothing is sent to Google or to anyone else.",
                     "figure.stand")
                fact("Course maps and wind",
                     "A course fetched with a GolfKit key comes from Grassy, through GolfKit; its wind is a forecast by Open-Meteo.com. A course of your own uses neither.",
                     "map")
            } header: {
                Text("Built with")
            }

            Section {
                Button("Delete all swings and videos", role: .destructive) { confirmDelete = true }
                    .disabled(swings.isEmpty)
            } footer: {
                Text("\(swings.count) swing\(swings.count == 1 ? "" : "s") stored on this iPhone. Deleting the app also removes everything.")
            }
        }
        .themedList()
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Delete every swing, video and measurement, and any course kept for course mode? This can't be undone.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete everything", role: .destructive) {
                for swing in swings { context.delete(swing) }
                try? context.save()
                VideoStore.deleteAll()
                VideoStore.clearTemporaryFiles()
                CourseShelf.removeAll()
                CourseSession.shared.end()
            }
        }
    }
}
