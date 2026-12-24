import Foundation

/// Courses kept on this iPhone for course mode, one file each. A course is here either for
/// the round in play (a day at most) or for good, as GolfKit's notice on its answers allowed
/// when it was fetched (`CourseKeeping`). Like the swings, the files are left out of backups
/// and cannot be read while the phone is locked. They never leave the phone.
enum CourseShelf {
    private static let folder: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        var folder = base.appendingPathComponent("Courses", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder
    }()

    private static func read(_ url: URL) -> SavedCourse? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(SavedCourse.self, from: data)
    }

    /// Every course on the shelf that may still be used, newest first. One whose day is up,
    /// or that can no longer be read, is removed as it is found.
    static func all(now: Date = Date()) -> [SavedCourse] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        var out: [SavedCourse] = []
        var removed = 0
        for url in files where url.pathExtension == "json" {
            if let saved = read(url), saved.use(now: now) != .discard {
                out.append(saved)
            } else {
                try? FileManager.default.removeItem(at: url)
                removed += 1
            }
        }
        if removed > 0 { Diagnostics.note("Course mode: removed \(removed) courses held for a round that is over") }
        return out.sorted { $0.savedAt > $1.savedAt }
    }

    static func find(course: String, tee: CourseTee, now: Date = Date()) -> SavedCourse? {
        let url = folder.appendingPathComponent(CourseKeeping.fileName(course: course, tee: tee))
        guard let saved = read(url), saved.round.courseId == course, saved.round.tee == tee else { return nil }
        return saved.use(now: now) == .discard ? nil : saved
    }

    static func save(_ saved: SavedCourse) {
        guard let data = try? JSONEncoder().encode(saved) else { return }
        let url = folder.appendingPathComponent(saved.fileName)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        } catch {
            Diagnostics.note("Course mode: a course could not be written to the phone")
        }
    }

    static func remove(_ saved: SavedCourse) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent(saved.fileName))
    }

    @discardableResult
    static func removeAll() -> Int {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for url in files { try? FileManager.default.removeItem(at: url) }
        return files.count
    }
}
