import Foundation
import Security

/// The golfer's own GolfKit key, typed once in Settings. Kept in the Keychain for this phone
/// only: it does not travel in a backup, and it is never written anywhere else. If the
/// Keychain will not take it, it is kept until the app closes and no longer.
enum CourseKey {
    private static let service = "SwingLab.course"
    private static let account = "golfkitKey"
    private static var unsaved: String?

    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func read() -> String? {
        var find = query
        find[kSecReturnData as String] = true
        find[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        if SecItemCopyMatching(find as CFDictionary, &result) == errSecSuccess,
           let data = result as? Data, let key = String(data: data, encoding: .utf8), !key.isEmpty {
            return key
        }
        return unsaved
    }

    static var isSet: Bool { read() != nil }

    static func save(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        clear()
        guard !trimmed.isEmpty else { return }
        var add = query
        add[kSecValueData as String] = Data(trimmed.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess {
            unsaved = trimmed
            Diagnostics.note("Course mode: the Keychain would not keep the key (status \(status)); held until the app closes")
        }
    }

    static func clear() {
        unsaved = nil
        SecItemDelete(query as CFDictionary)
    }
}

/// The one place the app talks to GolfKit, and the only address it uses. What can be asked
/// is `CourseAsk` (a course by name, then things about the chosen course); nothing in this
/// file knows where the phone is, and the privacy check fails if that changes.
enum CourseService {
    private static let address = "https://api.golfkit.dev/v1/tools/"

    static func send<Payload: Decodable & Sendable>(_ ask: CourseAsk, as type: Payload.Type)
        async -> Result<GolfKitReply.Answer<Payload>, GolfKitReply.Problem> {
        guard let key = CourseKey.read(), let url = URL(string: address + ask.tool) else {
            return .failure(.refused(code: "unauthorized", status: 401))
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 12)
        request.httpMethod = "POST"
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = ask.body
        // A session of its own that keeps nothing: no cookies, and no copy of an answer on disk
        // (GolfKit's terms allow its data to be shown, not stored).
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse else {
            Diagnostics.note("Course mode: \(ask.tool) got no answer")
            return .failure(.noAnswer)
        }
        let result = GolfKitReply.read(type, from: data, status: http.statusCode)
        if case .failure(let problem) = result {
            switch problem {
            case .refused(let code, let status):
                // The code is one of GolfKit's own fixed words, kept to letters to be sure.
                let word = String(code.filter { $0.isLetter || $0 == "_" }.prefix(30))
                Diagnostics.note("Course mode: \(ask.tool) refused (\(status) \(word))")
            case .unreadable(let status):
                Diagnostics.note("Course mode: \(ask.tool) answered \(status) in a form the app could not read")
            case .noAnswer:
                break
            }
        }
        return result
    }
}
