import Foundation
import Observation

/// Builds a swing's 3D figure, once, whoever asked for it.
///
/// The figure takes a while to make. It used to be made only when the 3D view was opened, so
/// the first opening meant a wait. Now it is also begun, quietly, the first time the swing's
/// clip is played on the swing screen (the owner's choice: not for every swing opened, only
/// one whose video is in play), and the 3D view joins a build already under way.
///
/// A build belongs to the swing's screen: it carries on if the 3D view is closed, and is
/// stopped when the swing's screen goes away.
@MainActor
@Observable
final class Body3DBuilder {
    static let shared = Body3DBuilder()

    enum Outcome {
        case built(Pose3DTrack)
        case failed
    }

    /// How far each build under way has got, 0 to 1.
    private(set) var progress: [UUID: Double] = [:]
    /// How each finished build ended. Forgotten when that swing's next build starts.
    private(set) var outcomes: [UUID: Outcome] = [:]
    @ObservationIgnored private var works: [UUID: Task<Pose3DTrack, Error>] = [:]

    func isBuilding(_ id: UUID) -> Bool { works[id] != nil }

    /// Whether a model starts at this swing's address and reaches its impact. Its first picture
    /// is read as "Address" and is where hip turn is counted from, so a model that starts late
    /// (no body found at address, or the swing measured again since) would mislabel both.
    nonisolated static func fits(_ model: Pose3DTrack, address: Double, impact: Double) -> Bool {
        guard let first = model.frames.first?.t, let last = model.frames.last?.t else { return false }
        return abs(first - address) <= 0.1 && last >= impact - 0.02
    }

    private enum Plan {
        case show(Pose3DTrack)
        case build(address: Double, top: Double, impact: Double, why: String?)
        case nothing
    }

    private func plan(_ swing: Swing) -> Plan {
        let m = swing.metrics
        let canBuild = swing.hasVideo && FileManager.default.fileExists(atPath: swing.videoURL.path)
        var why: String?
        if let data = swing.pose3DData, let saved = try? JSONDecoder().decode(Pose3DTrack.self, from: data),
           !saved.frames.isEmpty {
            // A saved model that no longer fits is built again when the clip is still there;
            // without the clip it is all there is.
            var fitsNow = true
            if let a = m?.addressTime, let i = m?.impactTime { fitsNow = Self.fits(saved, address: a, impact: i) }
            // One made by the phone's own body model is made again by the second one, which
            // sees the chest turn, when that can be done.
            let older = saved.model == nil && BodyModel3D.isAvailable && swing.poseData != nil
            if (fitsNow && !older) || !canBuild { return .show(saved) }
            why = fitsNow ? "3D body view: saved model is the older kind, building again"
                          : "3D body view: saved model no longer fits the swing, building again"
        }
        guard canBuild, let m, let a = m.addressTime, let t = m.topTime, let i = m.impactTime else { return .nothing }
        return .build(address: a, top: t, impact: i, why: why)
    }

    /// The saved figure, when there is one to show as it is.
    func ready(_ swing: Swing) -> Pose3DTrack? {
        if case .show(let saved) = plan(swing) { return saved }
        return nil
    }

    /// Starts building the swing's figure unless it has one, cannot have one, or one is being
    /// built. `pose`: the swing's 2D tracking if the caller has it decoded already.
    /// `early`: nobody is waiting for it (the clip was played), so it is not started on a
    /// hot phone, in Low Power Mode, beside another build or while the swing is being
    /// measured, and it runs at a lower priority.
    func start(_ swing: Swing, pose: PoseTrack?, early: Bool) {
        let id = swing.id
        guard works[id] == nil, case .build(let a, let t, let i, let why) = plan(swing) else { return }
        if early {
            let heat = ProcessInfo.processInfo.thermalState
            guard works.isEmpty, !MeasuringNow.shared.isMeasuring(id), !ProcessInfo.processInfo.isLowPowerModeEnabled,
                  heat == .nominal || heat == .fair else { return }
            Diagnostics.note("3D body view: begun when the clip was played")
        }
        if let why { Diagnostics.note(why) }
        outcomes[id] = nil
        progress[id] = 0
        let url = swing.videoURL
        let times = Pose3DExtractor.sampleTimes(address: a, top: t, impact: i)
        // The second body model when it is there and the 2D tracking can say where the golfer
        // is; the phone's own model otherwise, and when the second one fails.
        let pose2D = BodyModel3D.isAvailable ? (pose ?? swing.decodePoseTrack()) : nil
        // Marked when the second model had its chance, so that it is not tried again each
        // time the swing's 3D view is opened.
        let secondHadItsChance = BodyModel3D.isAvailable && swing.poseData != nil
        let lefty = swing.metrics?.detectedLeftHanded ?? swing.isLeftHanded
        let work = Task.detached(priority: early ? .utility : .userInitiated) { () async throws -> Pose3DTrack in
            let report: @Sendable (Double) -> Void = { p in
                Task { @MainActor in
                    if Body3DBuilder.shared.works[id] != nil { Body3DBuilder.shared.progress[id] = p }
                }
            }
            if let pose2D {
                do {
                    let made = try await BodyModel3D.extract(url: url, times: times, pose: pose2D, leftHanded: lefty,
                                                             note: { Diagnostics.note($0) }, progress: report)
                    if Body3DBuilder.fits(made, address: a, impact: i) { return made }
                    Diagnostics.note("3D body view: the second body model read \(made.frames.count) pictures, not the whole swing; using the phone's own")
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    let reason = error as NSError
                    Diagnostics.note("3D body view: the second body model failed (\(reason.domain) \(reason.code)); using the phone's own")
                }
            }
            var own = try await Pose3DExtractor.extract(url: url, times: times, progress: report)
            if secondHadItsChance { own.model = Pose3DTrack.ownModelAfterSecond }
            return own
        }
        works[id] = work
        let began = Date()
        Task {
            let outcome = await work.result
            // A build stopped and started again in the meantime is not this one's to finish.
            guard self.works[id] == work else { return }
            self.works[id] = nil
            self.progress[id] = nil
            guard swing.modelContext != nil, !swing.isDeleted else { return }
            switch outcome {
            case .success(let result):
                // Kept only if it runs from address to impact: half a model would show the
                // wrong position as "Address" or "Impact".
                if Self.fits(result, address: a, impact: i) {
                    swing.pose3DData = try? JSONEncoder().encode(result)
                    Diagnostics.note("3D body view: built by \(result.model == Pose3DTrack.secondModel ? "the second body model" : "the phone's own model"), \(result.frames.count) pictures in \(Int(Date().timeIntervalSince(began))) s")
                    if result.model == Pose3DTrack.secondModel {
                        let sign = Kinematics.turnSign(result, topIndex: result.index(nearest: t))
                        switch Kinematics.topTurn(result, topTime: t, impactTime: i, sign: sign).doubt {
                        case .oneBlock: Diagnostics.note("3D body view: chest and hips read as one block, no turn shown")
                        case .beyondABody: Diagnostics.note("3D body view: turn read further than a body goes, no turn shown")
                        case nil: break
                        }
                    }
                    self.outcomes[id] = .built(result)
                } else {
                    let late = Int((((result.frames.first?.t ?? a) - a) * 1000).rounded())
                    let short = Int(((i - (result.frames.last?.t ?? i)) * 1000).rounded())
                    Diagnostics.note("3D body view: not kept, \(result.frames.count) pictures read, starts \(late) ms after address, ends \(short) ms before impact")
                    self.outcomes[id] = .failed
                }
            case .failure(let error):
                // A build that was stopped has no outcome: the next asking starts it afresh.
                if !(error is CancellationError) {
                    let reason = error as NSError
                    Diagnostics.note("3D body view: could not be built (\(reason.domain) \(reason.code))")
                    self.outcomes[id] = .failed
                }
            }
        }
    }

    /// Stops the swing's build, if one is under way (its screen went away).
    func stop(_ id: UUID) {
        guard let work = works[id] else { return }
        work.cancel()
        works[id] = nil
        progress[id] = nil
    }
}
