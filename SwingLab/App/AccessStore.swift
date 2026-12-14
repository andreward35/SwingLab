import Foundation
import Security
import Observation
import SwiftUI

/// Small values kept in the Keychain so they survive deleting and reinstalling the app.
/// Falls back to ordinary settings storage if the Keychain isn't available.
enum SecureStore {
    private static let service = "SwingLab.access"
    private static var notedFailure = false

    static func read(_ key: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data {
            return data
        }
        return UserDefaults.standard.data(forKey: "access." + key)
    }

    static func write(_ key: String, _ data: Data) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess {
            UserDefaults.standard.set(data, forKey: "access." + key)
            // Without the Keychain the count doesn't survive deleting the app. Said once per start.
            if !notedFailure {
                notedFailure = true
                Diagnostics.note("Keychain would not save (status \(status)); kept in ordinary settings instead")
            }
        }
    }
}

/// Who may analyse swings right now: invited members always, everyone else a few times a month.
@MainActor
@Observable
final class AccessStore {
    static let shared = AccessStore()

    private(set) var deviceCode: String
    private(set) var invited = false
    private(set) var usage = UsageRecord()
    private(set) var clock = ClockGuard()

    private init() {
        if let data = SecureStore.read("deviceCode"), let code = String(data: data, encoding: .utf8), code.count == 8 {
            deviceCode = code
        } else {
            deviceCode = AccessRules.makeDeviceCode()
            SecureStore.write("deviceCode", Data(deviceCode.utf8))
        }
        if let data = SecureStore.read("usage"), let saved = try? JSONDecoder().decode(UsageRecord.self, from: data) {
            usage = saved
        }
        if let data = SecureStore.read("clock"), let saved = try? JSONDecoder().decode(ClockGuard.self, from: data) {
            clock = saved
        }
        AccessRules.begin(&clock, now: Date())
        save()
        if let data = SecureStore.read("invite"), let code = String(data: data, encoding: .utf8) {
            invited = AccessRules.isValid(invite: code, deviceCode: deviceCode)
        }
        // Used only by the automated screenshot run: -fakeUsed N pretends N free analyses are gone.
        let fake = UserDefaults.standard.integer(forKey: "fakeUsed")
        if fake > 0 { usage = UsageRecord(month: clock.confirmedMonth, count: fake) }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(usage) { SecureStore.write("usage", data) }
        if let data = try? JSONEncoder().encode(clock) { SecureStore.write("clock", data) }
    }

    var usedThisMonth: Int { usage.used(in: clock.confirmedMonth) }
    var remaining: Int { max(0, AccessRules.freeAnalysesPerMonth - usedThisMonth) }
    var canAnalyse: Bool { invited || remaining > 0 }
    /// The phone says it's a new month, but that hasn't been confirmed online.
    var awaitingOnlineCheck: Bool { AccessRules.awaitingOnlineCheck(clock, now: Date()) }

    var statusLine: String {
        if invited { return "Invited member · unlimited analyses" }
        if remaining == 0 {
            if awaitingOnlineCheck { return "Free analyses used · go online once to start the new month" }
            let reset = AccessRules.resetDate(afterMonth: clock.confirmedMonth)
            return "Free analyses used · more on \(reset?.formatted(date: .abbreviated, time: .omitted) ?? "the 1st")"
        }
        return "\(remaining) of \(AccessRules.freeAnalysesPerMonth) free analyses left this month"
    }

    /// Call once for each swing that was actually measured.
    func recordAnalysis() {
        guard !invited else { return }
        usage.add(in: clock.confirmedMonth)
        save()
    }

    /// Accepts an invite code if it was made for this phone.
    func redeem(_ code: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AccessRules.isValid(invite: trimmed, deviceCode: deviceCode) else { return false }
        SecureStore.write("invite", Data(trimmed.utf8))
        invited = true
        return true
    }

    /// Asks the internet what the date really is. A new month's allowance only starts after this succeeds.
    func checkDateOnline() async {
        guard !invited else { return }
        guard let real = await NetworkClock.now() else {
            Diagnostics.note("Date check: no answer")
            return
        }
        Diagnostics.note("Date check: answered")
        AccessRules.confirm(&clock, usage: &usage, networkNow: real)
        save()
    }
}

/// The real date, read from the "Date" header a web server sends with every reply.
enum NetworkClock {
    static func now() async -> Date? {
        guard let url = URL(string: "https://www.apple.com/") else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 6)
        request.httpMethod = "HEAD"
        // A session of its own that keeps nothing: no cookies sent or stored, nothing cached on disk.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCache = nil
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse,
              let header = http.value(forHTTPHeaderField: "Date") else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: header)
    }
}

/// The membership screen: what you have left, your device code to send for an invite, and where to enter one.
struct AccessSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var message: String?
    private var access: AccessStore { AccessStore.shared }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Label(access.statusLine, systemImage: access.invited ? "checkmark.seal.fill" : "gauge.with.dots.needle.33percent")
                        .foregroundStyle(access.invited ? Theme.good : Theme.text)
                    if !access.invited {
                        Text("SwingLab is invite-only. Without an invite you get \(AccessRules.freeAnalysesPerMonth) analysed swings each month. After that you can still record, replay in slow motion and draw on your swings.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Membership")
                }

                if !access.invited {
                    Section {
                        HStack {
                            Text(AccessRules.display(access.deviceCode))
                                .font(.title2.monospaced().bold())
                            Spacer()
                            Button {
                                UIPasteboard.general.string = AccessRules.display(access.deviceCode)
                                message = "Device code copied."
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                        }
                    } header: {
                        Text("Your device code")
                    } footer: {
                        Text("Send this code to the person inviting you. They'll send back an invite code made for this phone only.")
                    }

                    Section {
                        TextField("Paste your invite code", text: $code, axis: .vertical)
                            .lineLimit(2...4)
                            .font(.footnote.monospaced())
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Paste from clipboard") {
                            code = UIPasteboard.general.string ?? code
                        }
                        Button("Use invite code") {
                            message = access.redeem(code) ? "You're in. Analyses are now unlimited on this phone."
                                : "That code doesn't match this phone. Check it was made for device code \(AccessRules.display(access.deviceCode))."
                        }
                        .disabled(code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    } header: {
                        Text("Invite code")
                    }
                }

                if let message {
                    Section { Text(message).font(.callout) }
                }
            }
            .themedList()
            .navigationTitle("Membership")
            .navigationBarTitleDisplayMode(.inline)
            .task { await access.checkDateOnline() }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(Theme.accent)
    }
}
