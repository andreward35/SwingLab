import SwiftUI
import SwiftData

/// "On the course": pick the course and tees at the first tee, then one card per hole with
/// yards from where the golfer stands. Off unless turned on in Settings. Everything on the
/// card is shown, never judged, and none of it is advice on what to hit.
struct CourseModeView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Query(sort: \Swing.date) private var swings: [Swing]
    @AppStorage("focusArea") private var focusRaw = FocusArea.auto.rawValue
    @State private var query = ""
    @State private var confirmEnd = false
    @State private var lastSession: String?

    private var session: CourseSession { CourseSession.shared }
    private var location: CourseLocation { CourseLocation.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch session.stage {
                    case .choosing:
                        choosing
                    case .loading(let done, let total):
                        loading(done: done, of: total)
                    case .playing:
                        if let round = session.round { playing(round) }
                    }
                    if let message = session.message {
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(Theme.watch)
                            .card()
                    }
                }
                .padding(16)
            }
            .background(Theme.background.ignoresSafeArea())
            .navigationTitle("On the course")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if session.stage == .playing {
                        Button("End round", role: .destructive) { confirmEnd = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("End this round?",
                                isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End round", role: .destructive) {
                    session.end()
                    location.stop()
                }
            }
        }
        .tint(Theme.accent)
        .onAppear {
            // Launch argument used by the automated screenshot run: -showCourse YES.
            if UserDefaults.standard.bool(forKey: "showCourse"), session.round == nil { session.showDemo() }
            session.readShelf()
            startLocation()
            lastSession = Self.lastSessionLine(swings)
        }
        .onDisappear { location.stop() }
        .onChange(of: session.stage) { _, now in
            if now == .playing { startLocation() }
        }
        .onChange(of: phase) { _, now in
            guard session.stage == .playing else { return }
            if now == .active { startLocation() } else if now == .background { location.stop() }
        }
        .onChange(of: location.position) { _, now in
            guard session.following, let now, let round = session.round,
                  let number = CourseMaths.holeNumber(at: now, in: round.holes, current: session.holeNumber),
                  number != session.holeNumber else { return }
            session.holeNumber = number
        }
    }

    /// The phone is only asked where it is once a round is being played, and never for the
    /// screenshot run's made-up course.
    private func startLocation() {
        guard session.stage == .playing, session.demoPosition == nil else { return }
        location.start()
    }

    /// What the last range session kept showing, when it showed anything.
    private static func lastSessionLine(_ swings: [Swing]) -> String? {
        guard let latest = SessionSummary.latest(in: swings)?.summary,
              latest.mainFault != nil || latest.mainTendency != nil, !latest.headline.isEmpty else { return nil }
        return latest.headline
    }

    // MARK: Choosing a course

    @ViewBuilder private var shelfCard: some View {
        if !session.shelf.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("On this iPhone").eyebrow()
                ForEach(session.shelf) { course in
                    HStack(spacing: 8) {
                        Button {
                            Task { await session.play(course) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(course.round.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                                Text(course.round.tee.title + (course.forGood ? " · kept" : " · held for today's round"))
                                    .font(.caption).foregroundStyle(Theme.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(session.busy)
                        Button(role: .destructive) { session.forget(course) } label: {
                            Image(systemName: "trash").font(.footnote)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityLabel("Remove this course from the iPhone")
                    }
                    .padding(.vertical, 4)
                }
                Text("Played from the phone's own copy: nothing is asked of GolfKit but the wind.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            .card()
        }
    }

    @ViewBuilder private var choosing: some View {
        shelfCard
        if !CourseKey.isSet {
            VStack(alignment: .leading, spacing: 8) {
                Text("A GolfKit key is needed").font(.headline).foregroundStyle(Theme.text)
                Text("Course maps come from GolfKit, which charges a few cents a round to your own account. Add your key in Settings (the gear on the home screen), under On the course.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            .card()
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("Which course").eyebrow()
                TextField("Course name", text: $query)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit { Task { await session.search(query) } }
                    .padding(12)
                    .background(Theme.raised, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                Button {
                    Task { await session.search(query) }
                } label: {
                    Label(session.busy ? "Asking…" : "Search", systemImage: "magnifyingglass")
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(session.busy || query.trimmingCharacters(in: .whitespaces).isEmpty)
                if session.lastCourseId != nil, session.picked == nil {
                    Button {
                        Task { await session.chooseLast() }
                    } label: {
                        Label("The course I played last", systemImage: "clock.arrow.circlepath")
                    }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(session.busy)
                }
                Text("The app sends the name you type and the course you pick. It never sends where you are.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            .card()

            if let picked = session.picked {
                VStack(alignment: .leading, spacing: 10) {
                    Text(picked.name).font(.headline).foregroundStyle(Theme.text)
                    if session.tees.isEmpty {
                        if session.busy { ProgressView() }
                    } else {
                        Text("Which tees").eyebrow()
                        ForEach(session.tees) { tee in
                            Button {
                                Task { await session.start(tee: tee) }
                            } label: {
                                HStack {
                                    Text(tee.title)
                                    Spacer()
                                    Image(systemName: "chevron.right").font(.footnote)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(SecondaryButtonStyle())
                            .disabled(session.busy)
                        }
                    }
                }
                .card()
            } else if session.searched {
                VStack(alignment: .leading, spacing: 10) {
                    Text(session.results.isEmpty ? "No course found by that name" : "Courses").eyebrow()
                    ForEach(session.results) { course in
                        courseRow(course)
                    }
                }
                .card()
            }
        }
    }

    private func courseRow(_ course: GolfKitReply.CourseFound) -> some View {
        let mapped = course.holeGeometryAvailable ?? false
        return Button {
            Task { await session.choose(course) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(course.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
                Text(mapped ? course.detail : course.detail + " · holes not mapped")
                    .font(.caption).foregroundStyle(Theme.secondaryText)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!mapped || session.busy)
        .opacity(mapped ? 1 : 0.5)
    }

    private func loading(done: Int, of total: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fetching the course").font(.headline).foregroundStyle(Theme.text)
            ProgressView(value: Double(done), total: Double(max(total, 1)))
            Text("Hole \(min(done + 1, total)) of \(total). After this the yardages need no signal.")
                .font(.footnote).foregroundStyle(Theme.secondaryText)
        }
        .card()
    }

    // MARK: Playing

    @ViewBuilder private func playing(_ round: CourseRoundData) -> some View {
        let hole = round.hole(session.holeNumber) ?? round.holes[0]
        let position = session.demoPosition ?? location.position
        let onCourse = position.flatMap { CourseMaths.holeNumber(at: $0, in: round.holes, current: nil) } != nil
        let live = onCourse ? position.map { CourseMaths.reading(from: $0, on: hole) } : nil
        let reading = live ?? CourseMaths.readingFromTee(of: hole)

        header(round)
        holeCard(hole, reading: reading, live: live != nil, hasPosition: position != nil)
        if let reading {
            aheadCard(hole, reading: reading)
            windCard(reading)
        }
        gameCard
        footer
    }

    private func header(_ round: CourseRoundData) -> some View {
        var facts = [round.tee.title]
        if let par = round.totalPar { facts.append("par \(par)") }
        if let yards = round.totalYards { facts.append("\(yards) yards") }
        return VStack(alignment: .leading, spacing: 2) {
            Text(round.name).font(.title3.weight(.bold)).foregroundStyle(Theme.text)
            Text(facts.joined(separator: " · ")).font(.footnote).foregroundStyle(Theme.secondaryText)
        }
        .padding(.horizontal, 4)
    }

    private func whereLine(live: Bool, hasPosition: Bool) -> String? {
        if live {
            return session.demoPosition == nil ? CourseMaths.gpsNote(accuracyYards: location.accuracyYards) : nil
        }
        if location.state == .refused {
            return "Location is off for SwingLab, so yards are from the tee. It can be turned on in the Settings app, under SwingLab."
        }
        if hasPosition { return "You are not on this course, so yards are from the tee." }
        return "Waiting for the phone to find where you are. Until then, yards are from the tee."
    }

    private func holeCard(_ hole: CourseHole, reading: HoleReading?, live: Bool, hasPosition: Bool) -> some View {
        var facts: [String] = []
        if let par = hole.par { facts.append("Par \(par)") }
        if let yards = hole.cardYards { facts.append("\(yards) yards") }
        return VStack(spacing: 10) {
            HStack {
                Button { session.step(-1) } label: {
                    Image(systemName: "chevron.left").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous hole")
                Spacer()
                VStack(spacing: 2) {
                    Text("Hole \(hole.number)").font(.title2.weight(.bold)).foregroundStyle(Theme.text)
                    Text(facts.joined(separator: " · ")).font(.subheadline).foregroundStyle(Theme.secondaryText)
                }
                Spacer()
                Button { session.step(1) } label: {
                    Image(systemName: "chevron.right").font(.title3.weight(.semibold)).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next hole")
            }

            if let middle = reading?.toCenter {
                Text("\(middle)")
                    .font(.system(size: 84, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Theme.text)
                Text(live ? "yards to the middle of the green" : "yards from the tee to the middle of the green")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            } else {
                Text("The green is not mapped for this hole.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
            if let front = reading?.toFront, let back = reading?.toBack {
                Text("Front \(front) · Back \(back)")
                    .font(.headline.monospacedDigit()).foregroundStyle(Theme.text)
            }
            if let note = whereLine(live: live, hasPosition: hasPosition) {
                Text(note).font(.footnote).foregroundStyle(Theme.watch).multilineTextAlignment(.center)
            }
            Toggle("Follow me from hole to hole", isOn: Binding(get: { session.following },
                                                              set: { session.following = $0 }))
                .font(.subheadline)
                .foregroundStyle(Theme.text)
                .padding(.top, 4)
            if !session.missing.isEmpty {
                Button("Fetch the \(session.missing.count) missing hole\(session.missing.count == 1 ? "" : "s")") {
                    Task { await session.fetchMissing() }
                }
                .buttonStyle(SecondaryButtonStyle())
                .disabled(session.busy)
            }
        }
        .card()
    }

    private func aheadCard(_ hole: CourseHole, reading: HoleReading) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Ahead").eyebrow()
            if let corner = reading.cornerLine {
                Label(corner, systemImage: reading.bendsLeft ? "arrow.turn.up.left" : "arrow.turn.up.right")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.text)
            }
            ForEach(reading.hazards) { hazard in
                HStack(alignment: .top, spacing: 10) {
                    Circle().fill(hazard.kind == .water ? Theme.info : Theme.watch).frame(width: 9, height: 9).padding(.top, 5)
                    Text(hazard.line).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.text)
                }
            }
            if hole.hazards.isEmpty {
                Text("No bunkers or water are mapped for this hole. That is not the same as none being there.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            } else if reading.hazards.isEmpty {
                Text("No mapped bunker or water between here and the green.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
        }
        .card()
    }

    private func windCard(_ reading: HoleReading) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Wind").eyebrow()
                Spacer()
                Button {
                    Task { await session.refreshWind() }
                } label: {
                    Image(systemName: "arrow.clockwise").font(.footnote.weight(.semibold))
                }
                .disabled(session.windBusy)
                .accessibilityLabel("Ask for the wind again")
            }
            if let wind = session.wind, let bearing = reading.shotBearing {
                let when = wind.asOf.map { " at " + $0 } ?? ""
                Text(CourseMaths.wind(wind, onShotToward: bearing).line)
                    .font(.headline).foregroundStyle(Theme.text)
                Text("The forecast for the course" + when + ", against the line of this shot. Not measured where you stand.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            } else {
                Text(session.windBusy ? "Asking…" : "No wind reading yet.")
                    .font(.subheadline).foregroundStyle(Theme.secondaryText)
            }
        }
        .card()
    }

    @ViewBuilder private var gameCard: some View {
        let lines = CourseMaths.gameLines(choice: PracticeChoice(raw: focusRaw), lastSession: lastSession)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your game").eyebrow()
                ForEach(lines, id: \.self) { line in
                    Text(line).font(.subheadline).foregroundStyle(Theme.text)
                }
                Text("A reminder from the range, not a prediction for this shot.")
                    .font(.footnote).foregroundStyle(Theme.secondaryText)
            }
            .card()
        }
    }

    private var footer: some View {
        var lines = ["Course data: Grassy, through GolfKit. Yardages are worked out on this iPhone; where you are is never sent."]
        lines.append(contentsOf: session.credits)
        if session.demoPosition == nil {
            lines.append(CourseMaths.costLine(spentMicros: session.spentMicros, balanceMicros: session.balanceMicros))
        }
        if session.demoPosition != nil {
            lines.append("A made-up course.")
        } else if let saved = session.saved, saved.forGood {
            lines.append("This course is kept on this iPhone, as GolfKit's licence allows for a course you chose. It is fetched afresh after a year.")
        } else if session.saved != nil {
            lines.append("This course is held on this iPhone for a day, for this round. GolfKit's licence did not mark it as one that may be kept longer, so it is fetched again next time.")
        } else {
            lines.append("This course is not on the iPhone: part of it did not arrive.")
        }
        return VStack(alignment: .leading, spacing: 10) {
            Text(lines.joined(separator: "\n"))
                .font(.caption)
                .foregroundStyle(Theme.secondaryText)
            if session.demoPosition == nil {
                Button("Fetch this course again") { Task { await session.fetchAgain() } }
                    .buttonStyle(SecondaryButtonStyle())
                    .disabled(session.busy || !CourseKey.isSet)
            }
        }
        .padding(.horizontal, 4)
    }
}

/// Settings > On the course: the switch, the golfer's own GolfKit key, and what is sent.
struct CourseSettingsSection: View {
    @AppStorage("courseMode") private var courseMode = false
    @State private var typed = ""
    @State private var hasKey = CourseKey.isSet
    @State private var courses = 0

    var body: some View {
        Section {
            Toggle("Course mode", isOn: $courseMode)
            if courseMode {
                if hasKey {
                    HStack {
                        Label("GolfKit key saved on this iPhone", systemImage: "key.fill")
                            .foregroundStyle(Theme.text)
                        Spacer()
                        Button("Remove", role: .destructive) {
                            CourseKey.clear()
                            hasKey = false
                        }
                    }
                } else {
                    SecureField("Your GolfKit key", text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button("Save key") {
                        CourseKey.save(typed)
                        typed = ""
                        hasKey = CourseKey.isSet
                    }
                    .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if courses > 0 {
                    Button("Remove the \(courses) course\(courses == 1 ? "" : "s") kept on this iPhone", role: .destructive) {
                        CourseShelf.removeAll()
                        CourseSession.shared.end()
                        courses = 0
                    }
                }
            }
        } header: {
            Text("On the course")
        } footer: {
            footerText
        }
        .onAppear { courses = CourseShelf.all().count }
    }

    private var footerText: some View {
            Text("Off unless you turn it on. With it on, the app asks GolfKit for the course you pick: its holes, its mapped bunkers and water, and the wind. It sends the name you search for, the course and tees you choose, and your key. It never sends where you are: yards are worked out on this iPhone. Fetching a course costs a few cents from your own GolfKit balance. A course you played is kept on this iPhone where GolfKit's licence allows, otherwise for a day.")
    }
}
